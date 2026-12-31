defmodule GoodFlows.CodeReviews do
  @moduledoc """
  Code reviews of a change request (the `code-reviews` capability): what a
  reviewer found on one commit, kept as long as the change request.

  `post/3` stores a `code-review/1` document once and nothing changes it
  afterwards. It locks the change request's row, so the posts, state changes
  and merges of one change request happen one at a time: a review is stored
  once, never past 100 of them and never on a merged or closed change
  request. Each stored review records one `code_review_posted` event
  (`GoodFlows.ProjectEvents`) in the same transaction, with its id, commit,
  `dirty`, outcome and finding counts and none of its text.

  Every review returned has `covers_head`: whether it reviewed committed
  code that is still the current head, under the rule by which a verify run
  counts there (`GoodFlows.ChangeRequests.Grading.counts?/4`), worked out
  once for all the reviews of a list. The ignored
  paths come from the policy version of the stored verdict, which stays as
  it was once the change request is merged or closed. The reads take no lock,
  so they never delay a writer. `list/1` and `get/2` read the reviews with the
  head, the target branch and that policy version in one SQL statement, so a
  review posted after the head moved is never compared with the head from
  before. `list_at/2` goes by those its caller has read.

  A stored review recomputes the change request's verdict in the same
  transaction; a post that stores nothing recomputes nothing. What a review
  does to the verdict is up to the policy's `code_review` section, which
  `GoodFlows.ChangeRequests.Rules` applies to `verdict_inputs/1`. Under the
  default policy it changes no state, reason or review item.

  Findings and reports are never logged, and a
  database error, which can quote them, is raised as
  `GoodFlows.CodeReviews.StorageError`.
  """
  import Ecto.Query

  alias GoodFlows.ChangeRequests
  alias GoodFlows.ChangeRequests.ChangeRequest
  alias GoodFlows.CodeReviews.{CodeReview, Document, StorageError}
  alias GoodFlows.DocumentErrors
  alias GoodFlows.FeatureIndex
  alias GoodFlows.JsonDocument
  alias GoodFlows.MergeQueue
  alias GoodFlows.ProjectEvents
  alias GoodFlows.Repo
  alias GoodFlows.Review
  alias GoodFlows.ReviewPolicies
  alias GoodFlows.StoredChanges.Follow
  alias GoodFlows.WorkflowRuns.Validator, as: RunValidator

  @max_reviews 100
  @summary_fields CodeReview.__schema__(:fields) -- [:findings, :report]

  @doc "How many reviews a change request holds at most."
  @spec max_reviews() :: pos_integer()
  def max_reviews, do: @max_reviews

  @doc """
  Stores a review from a normalized body, posted by `actor`. A review whose
  `review_id` the change request already has is returned as `:existing` when
  it is the same JSON value, in every state of the change request, and is
  `:review_id_conflict` when it is not. A new one is refused on a merged or
  closed change request, then past #{@max_reviews} reviews.
  """
  @spec post(ChangeRequest.t(), Review.actor(), term()) ::
          {:ok, :created | :existing, CodeReview.t()}
          | {:error,
             {:invalid_body, DocumentErrors.errors()}
             | :review_id_conflict
             | {:change_request_not_active, String.t()}
             | :code_review_limit}
  def post(%ChangeRequest{id: id}, actor, body) do
    with :ok <- Document.validate(body) do
      digest = JsonDocument.digest(body)

      fn ->
        change_request =
          Repo.one!(from c in ChangeRequest, where: c.id == ^id, lock: "FOR UPDATE")

        {status, review} = post_locked(change_request, actor, body, digest)
        verdict = ChangeRequests.verdict(change_request)
        version = verdict && verdict.policy_version
        {status, change_request |> put_covers_head(version, [review]) |> hd()}
      end
      |> transaction()
      |> tap(fn _ -> MergeQueue.run_scheduled() end)
      |> case do
        {:ok, {status, review}} -> {:ok, status, Repo.preload(review, :account_user)}
        {:error, reason} -> {:error, reason}
      end
    end
  end

  defp transaction(fun) do
    Repo.transaction(fun)
  rescue
    error in Postgrex.Error -> reraise StorageError, error, __STACKTRACE__
  end

  defp post_locked(change_request, actor, document, digest) do
    case Repo.one(where(of(change_request), review_id: ^document["review_id"])) do
      nil ->
        review = store_new(change_request, actor, document, digest)
        Follow.lock(change_request.project_id, [change_request])
        record_posted(change_request, review, actor)
        ChangeRequests.recompute(change_request)
        {:created, review}

      %CodeReview{digest: ^digest} = review ->
        {:existing, review}

      %CodeReview{} ->
        Repo.rollback(:review_id_conflict)
    end
  end

  defp store_new(change_request, actor, document, digest) do
    if ChangeRequests.require_active(change_request) != :ok,
      do: Repo.rollback({:change_request_not_active, change_request.state})

    count = Repo.aggregate(of(change_request), :count)
    if count >= @max_reviews, do: Repo.rollback(:code_review_limit)

    counts = Enum.frequencies_by(document["findings"], & &1["severity"])

    Repo.insert!(
      %CodeReview{
        change_request_id: change_request.id,
        position: count + 1,
        review_id: document["review_id"],
        digest: digest,
        commit: document["commit"],
        dirty: document["dirty"],
        reviewer_name: document["reviewer"]["name"],
        reviewer_model: document["reviewer"]["model"],
        outcome: document["outcome"],
        blocker_count: Map.get(counts, "blocker", 0),
        should_fix_count: Map.get(counts, "should_fix", 0),
        note_count: Map.get(counts, "note", 0),
        findings: document["findings"],
        report: document["report"],
        account_user_id: actor.account_user.id,
        api_key_id: actor.api_key && actor.api_key.id,
        inserted_at: DateTime.utc_now()
      },
      log: false
    )
  end

  defp record_posted(change_request, review, actor) do
    data = %{
      "review_id" => review.review_id,
      "commit" => review.commit,
      "dirty" => review.dirty,
      "outcome" => review.outcome,
      "finding_counts" => %{
        "blocker" => review.blocker_count,
        "should_fix" => review.should_fix_count,
        "note" => review.note_count
      }
    }

    %{project_id: project_id, number: number} = change_request
    ProjectEvents.record(project_id, number, "code_review_posted", data, actor)
  end

  @typedoc """
  What the verdict reads of a change request's reviews. Only a review of
  committed code (`dirty` false) counts, whichever commit it names.

    * `deciding` - the newest counting review, or nil
    * `newest` - the `review_id` of the newest review, counting or not, or nil
    * `failed` - how many counting reviews failed since the newest counting
      one with outcome `ship`, or in all when there is none
    * `stored` - how many reviews are stored, and `full?` whether that is the most
      a change request takes
  """
  @type verdict_input :: %{
          deciding: %{review_id: String.t(), commit: String.t(), outcome: String.t()} | nil,
          newest: String.t() | nil,
          failed: non_neg_integer(),
          stored: non_neg_integer(),
          full?: boolean()
        }

  @doc """
  The `t:verdict_input/0` of each of `change_requests`, by change request
  id, read in one query without findings and reports. The caller holds the
  change requests' row locks, so no review is added before its transaction
  ends.
  """
  @spec verdict_inputs([ChangeRequest.t()]) :: %{Ecto.UUID.t() => verdict_input()}
  def verdict_inputs([]), do: %{}

  def verdict_inputs(change_requests) do
    ids = Enum.map(change_requests, & &1.id)

    reviews =
      Repo.all(
        from r in CodeReview,
          where: r.change_request_id in ^ids,
          order_by: [desc: r.position],
          select: map(r, [:change_request_id, :review_id, :commit, :dirty, :outcome])
      )
      |> Enum.group_by(& &1.change_request_id)

    Map.new(ids, &{&1, verdict_input(Map.get(reviews, &1, []))})
  end

  @doc """
  What a `code_review` review item says of the change request's review
  `review_id`: its outline as the API serves it, without a finding's text or
  the report, and `failed_reviews`, the `failed` of `t:verdict_input/0`.
  It leaves out `covers_head`, which a new head can change: an approval
  carries only while this map stays the same.
  """
  @spec item_data(ChangeRequest.t(), String.t()) :: map()
  def item_data(%ChangeRequest{id: id} = change_request, review_id) do
    review =
      Repo.one!(
        from r in of(change_request),
          where: r.review_id == ^review_id,
          select: struct(r, ^@summary_fields)
      )

    %{^id => %{failed: failed}} = verdict_inputs([change_request])

    %{
      review_id: review.review_id,
      commit: review.commit,
      dirty: review.dirty,
      outcome: review.outcome,
      reviewer: reviewer(review),
      finding_counts: %{
        blocker: review.blocker_count,
        should_fix: review.should_fix_count,
        note: review.note_count
      },
      failed_reviews: failed
    }
  end

  @doc "Who reviewed, as the review says: a name and, when it gave one, a model."
  @spec reviewer(CodeReview.t()) :: map()
  def reviewer(%{reviewer_name: name, reviewer_model: nil}), do: %{name: name}
  def reviewer(%{reviewer_name: name, reviewer_model: model}), do: %{name: name, model: model}

  # `reviews` are newest first.
  defp verdict_input(reviews) do
    counting = Enum.reject(reviews, & &1.dirty)
    deciding = List.first(counting)
    newest = List.first(reviews)
    stored = length(reviews)

    %{
      deciding: deciding && Map.take(deciding, [:review_id, :commit, :outcome]),
      newest: newest && newest.review_id,
      failed: counting |> Enum.take_while(&(&1.outcome != "ship")) |> length(),
      stored: stored,
      full?: stored >= @max_reviews
    }
  end

  @doc """
  Every review of the change request, newest stored first, each with its poster's
  membership and without its findings and report.
  """
  @spec list(ChangeRequest.t()) :: [CodeReview.t()]
  def list(%ChangeRequest{} = change_request),
    do: read(change_request, CodeReview, @summary_fields)

  @doc """
  `list/1` with `covers_head` for the head and target branch of the given
  change request and for `policy_version` (nil for the current one), even
  when newer ones are stored. A page passes those it shows.
  """
  @spec list_at(ChangeRequest.t(), non_neg_integer() | nil) :: [CodeReview.t()]
  def list_at(%ChangeRequest{} = change_request, policy_version) do
    query =
      from r in of(change_request),
        order_by: [desc: r.position],
        select: struct(r, ^@summary_fields),
        preload: :account_user

    put_covers_head(change_request, policy_version, Repo.all(query))
  end

  @doc "The change request's review `review_id`, whole, with its poster's membership."
  @spec get(ChangeRequest.t(), String.t()) :: {:ok, CodeReview.t()} | {:error, :not_found}
  def get(%ChangeRequest{} = change_request, review_id) do
    with true <- RunValidator.canonical_uuid?(review_id),
         query = where(CodeReview, review_id: ^review_id),
         [review] <- read(change_request, query, CodeReview.__schema__(:fields)) do
      {:ok, review}
    else
      _other -> {:error, :not_found}
    end
  end

  # Those of the change request's reviews that `reviews` picks, newest first,
  # with `covers_head` for the change request as it is now. Under READ
  # COMMITTED only a single statement sees one state of the database, so the
  # reviews are joined and not read apart.
  # A change request without any gives one row with a nil review.
  defp read(%ChangeRequest{id: id}, reviews, fields) do
    query =
      from c in ChangeRequest,
        left_join: v in assoc(c, :verdict),
        left_join: r in ^reviews,
        on: r.change_request_id == c.id,
        where: c.id == ^id,
        order_by: [desc: r.position],
        select:
          {struct(c, [:id, :project_id, :head, :target_branch]), v.policy_version,
           struct(r, ^fields)}

    case Repo.all(query) do
      [] ->
        raise Ecto.NoResultsError, queryable: query

      [{change_request, version, _review} | _] = rows ->
        reviews = for {_, _, %CodeReview{} = review} <- rows, do: review
        put_covers_head(change_request, version, Repo.preload(reviews, :account_user))
    end
  end

  defp of(%ChangeRequest{id: id}), do: from(r in CodeReview, where: r.change_request_id == ^id)

  # The head's commits and the policy decide only the reviews of an earlier
  # commit, so they are read only when there is one. Neither changes once
  # stored: Git facts are kept per head and target branch, policies per version.
  defp put_covers_head(%ChangeRequest{head: head} = change_request, policy_version, reviews) do
    covered =
      if head != nil and Enum.any?(reviews, &(not &1.dirty and &1.commit != head)),
        do:
          covered_commits(
            ChangeRequests.head_commits(change_request),
            ReviewPolicies.compiled(change_request.project_id, policy_version).ignore
          ),
        else: MapSet.new()

    Enum.map(reviews, fn review ->
      covers? = not review.dirty and (review.commit == head or review.commit in covered)
      %{review | covers_head: covers?}
    end)
  end

  @doc """
  The SHAs of `commits` (oldest first) that count at their head under
  `GoodFlows.ChangeRequests.Grading.counts?/4`: those after which every
  commit changes only ignored files. It reads each commit's files at most
  once, however many commits are then looked up in it.
  """
  @spec covered_commits([map()], [Regex.t()]) :: MapSet.t(String.t())
  def covered_commits(commits, ignore) do
    {_only_ignored?, covered} =
      commits
      |> Enum.reverse()
      |> Enum.reduce({true, MapSet.new()}, fn
        # `counts?/4` goes by the first commit with a SHA, the last one here.
        %{"sha" => sha}, {false, covered} ->
          {false, MapSet.delete(covered, sha)}

        %{"sha" => sha, "changed_files" => files}, {true, covered} ->
          {Enum.all?(files, &FeatureIndex.ignored?(&1, ignore)), MapSet.put(covered, sha)}
      end)

    covered
  end
end
