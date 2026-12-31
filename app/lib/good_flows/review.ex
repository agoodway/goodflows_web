defmodule GoodFlows.Review do
  @moduledoc """
  Review of change requests (the `change-request-review` capability): the
  review packet at the current head, answers bound to that head, and the
  tasks that `request_change` and `reject` answers create.

  `packet/1` reads the stored verdict and turns its reasons into items
  (`GoodFlows.Review.Items`) with the data a reviewer needs for each kind
  (`GoodFlows.Review.Packet`).

  `answer/4` stores an answer in one transaction: it checks the change
  request is `draft` or `open` (`:not_active`) before anything else, then
  the body, then (under the change request's row lock) that `head` is the
  current head (`{:stale_head, head}`), that the item exists at the head
  (`:not_found`), that the answer and option suit the item, and, for
  `scenario_set_approval` and `diff_set_weakened`, the policy's
  `scenarios.approver` (`:forbidden`), and last, for the project's
  orchestrator, the policy's `orchestrator.answer_reviews`
  (`{:orchestrator_forbidden, reason}`), which also limits `reapply/3` and
  `approve_all/5` but no carried answer. It replaces the item's earlier
  answer at the head (whose `open` task becomes `stale`), records an
  `approve` or `reject` decision on the set digest for a
  `scenario_set_approval` item, creates a task for `request_change` and
  `reject`, records `answer_recorded` (and `task_created`) and recomputes
  the verdict. The answer's actor (`t:actor/0`) is a membership, the key
  it used (nil in the dashboard and over MCP) and the channel (`cli`,
  `dashboard` or `mcp`);
  the answer, its decisions, its task and its events record that actor.
  Each answer records the item's content digest
  (`GoodFlows.Review.Packet.content_digests/3`).

  `carry/5`, called from every verdict recompute once the head has claims,
  copies the previous head's `approve` and `choose` answers, as answers
  with channel `carried`, to a head whose `diff.patch_id` equals the
  previous head's or whose commits since the previous head touch only
  goodflows docs and the policy's ignored paths. With `review.carry`
  `unchanged_items` it then also copies each still unanswered item's
  latest earlier answer when the item and its paths did not change, except a
  `code_review` item while the policy's `code_review.cover_head` is true.

  `packet/1` also gives each item its latest earlier answer: the most
  recently stored current answer to the same item id at another head,
  which never counts, with whether it can be re-applied and what changed
  since (`GoodFlows.Review.Packet.build/4`). `reapply/3` copies earlier
  `approve` and `choose` answers to the current head for a person, all or
  nothing, as answers that name their source in `reapplied_from`.

  `approve_all/5` approves several `unmapped_area` or `undriven_feature`
  items from the dashboard in one transaction with the same checks and
  effects per item, refusing all of them if any is answered at the head
  already, and recomputes the verdict once.

  `withdraw/4` ends an item's current `approve` or `choose` at the head from the
  dashboard (`answer_withdrawn`), leaving the item unanswered there, and
  recomputes the verdict. Set approval and weakened diff items have no
  withdrawal: their approval records a set decision it could not undo.

  A `diff_set_weakened` answer acts on the stored verdict's diff digest
  after it is stored: `reject` records a `reject` decision with its note,
  and `approve` records an `approve` decision, with this answer's
  actor, once every `diff_set_weakened` item of the stored
  verdict has a current `approve`. The accepted digest becomes the diff
  baseline, so the recompute drops those reasons. Storing a diff version
  supersedes every `diff_set_weakened` and `diff_only_set` answer
  (`supersede_diff_answers/1`), so they count only while the diff version
  they were given on is current.
  """
  import Ecto.Query

  alias GoodFlows.Accounts.{AccountUser, ApiKey}
  alias GoodFlows.ChangeRequests
  alias GoodFlows.ChangeRequests.{ChangeRequest, GitFacts, Params, Rules, Verdict}
  alias GoodFlows.DocumentErrors
  alias GoodFlows.FeatureIndex
  alias GoodFlows.MergeQueue
  alias GoodFlows.ProjectEvents
  alias GoodFlows.Repo
  alias GoodFlows.Review.{Answer, Items, Packet, Task}
  alias GoodFlows.ReviewPolicies.{Glob, Orchestrator}
  alias GoodFlows.ScenarioSets
  alias GoodFlows.TestReports.Shape

  @answers ~w(approve reject request_change choose)
  @max_note_bytes 10_000
  @uuid ~r/\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/

  @typedoc """
  Who acts: the membership, the key it used (nil for a signed-in member
  in the dashboard) and the channel. It is the actor of answers, scenario
  set decisions and project events (`GoodFlows.ProjectEvents.record/5`).
  """
  @type actor :: %{
          account_user: AccountUser.t(),
          api_key: ApiKey.t() | nil,
          channel: String.t()
        }

  @doc "The actor of an API request made with `api_key` by `account_user`."
  @spec cli_actor(AccountUser.t(), ApiKey.t()) :: actor()
  def cli_actor(%AccountUser{} = account_user, %ApiKey{} = api_key),
    do: %{account_user: account_user, api_key: api_key, channel: "cli"}

  @doc """
  The actor of an API request made with `api_key` by the key's own
  membership, which is loaded when the key does not carry it.
  """
  @spec cli_actor(ApiKey.t()) :: actor()
  def cli_actor(%ApiKey{} = api_key) do
    %ApiKey{account_user: %AccountUser{} = account_user} =
      api_key = Repo.preload(api_key, :account_user)

    cli_actor(account_user, api_key)
  end

  @doc "The actor of a signed-in member answering in the dashboard."
  @spec dashboard_actor(AccountUser.t()) :: actor()
  def dashboard_actor(%AccountUser{} = account_user),
    do: %{account_user: account_user, api_key: nil, channel: "dashboard"}

  @doc """
  The actor of a write made with `api_key` (`cli_actor/1`), or the given
  actor, such as `dashboard_actor/1` for a write a signed-in member makes
  in the dashboard.
  """
  @spec actor(ApiKey.t() | actor()) :: actor()
  def actor(%ApiKey{} = api_key), do: cli_actor(api_key)
  def actor(%{account_user: %AccountUser{}, channel: _channel} = actor), do: actor

  @doc "The actor of a member signed in to an MCP client through OAuth."
  @spec mcp_actor(AccountUser.t()) :: actor()
  def mcp_actor(%AccountUser{} = account_user),
    do: %{account_user: account_user, api_key: nil, channel: "mcp"}

  @doc """
  The review packet at the change request's current head. It reloads the
  change request `FOR SHARE` and builds the packet under that lock: every
  write a packet reads (Git facts, claims, answers, scenario sets, verdict
  recomputes) locks the row `FOR UPDATE` first, so the head and its inputs
  cannot change mid-read.
  """
  @spec packet(ChangeRequest.t()) :: Packet.t()
  def packet(%ChangeRequest{id: id}) do
    {:ok, packet} =
      Repo.transaction(fn ->
        change_request =
          Repo.one!(from c in ChangeRequest, where: c.id == ^id, lock: "FOR SHARE")

        verdict = Repo.get!(Verdict, id)

        Packet.build(
          change_request,
          verdict,
          current_answer_rows(change_request),
          earlier_answer_rows(change_request)
        )
      end)

    packet
  end

  # In one query, each item's most recently stored current answer at a
  # head other than the current one (`GoodFlows.Review.Packet.earlier/0`),
  # with whether any answer to the item was ever stored at the current
  # head, withdrawn and replaced ones included.
  defp earlier_answer_rows(%ChangeRequest{id: id, head: head}) do
    Repo.all(
      from a in Answer,
        left_join: u in assoc(a, :account_user),
        where: a.change_request_id == ^id and is_nil(a.superseded_at),
        where: fragment("? IS DISTINCT FROM ?", a.head, type(^head, :string)),
        distinct: a.item_id,
        order_by: [asc: a.item_id, desc: a.inserted_at, desc: a.id],
        select:
          {a, u,
           fragment(
             "EXISTS (SELECT 1 FROM review_answers h WHERE h.change_request_id = ? AND h.item_id = ? AND h.head IS NOT DISTINCT FROM ?)",
             a.change_request_id,
             a.item_id,
             type(^head, :string)
           )}
    )
    |> Map.new(fn {answer, account_user, answered_at_head} ->
      {answer.item_id, {%{answer | account_user: account_user}, answered_at_head}}
    end)
  end

  @doc """
  The current answers at the change request's head (nil included), as
  `%{item_id => answer}`.
  """
  @spec current_answers(ChangeRequest.t()) :: %{String.t() => String.t()}
  def current_answers(%ChangeRequest{} = change_request) do
    change_request
    |> current_query()
    |> select([a], {a.item_id, a.answer})
    |> Repo.all()
    |> Map.new()
  end

  defp current_answer_rows(change_request) do
    change_request
    |> current_query()
    |> preload(:account_user)
    |> Repo.all()
    |> Map.new(&{&1.item_id, &1})
  end

  defp current_query(%ChangeRequest{id: id, head: nil}),
    do:
      from(a in Answer,
        where: a.change_request_id == ^id and is_nil(a.superseded_at) and is_nil(a.head)
      )

  defp current_query(%ChangeRequest{id: id, head: head}),
    do:
      from(a in Answer,
        where: a.change_request_id == ^id and is_nil(a.superseded_at) and a.head == ^head
      )

  @doc """
  Stores an answer to item `item_id` from a normalized body (see the
  module documentation). Returns `{:ok, answer}` or `{:error, reason}`.
  """
  @spec answer(ChangeRequest.t(), actor(), String.t(), term()) ::
          {:ok, Answer.t()}
          | {:error,
             :not_active
             | :not_found
             | :forbidden
             | :stale_digest
             | {:orchestrator_forbidden, Orchestrator.reason()}
             | {:stale_head, String.t() | nil}
             | {:invalid_body, DocumentErrors.errors()}}
  def answer(
        %ChangeRequest{} = change_request,
        %{account_user: %AccountUser{}, channel: channel} = actor,
        item_id,
        body
      )
      when channel in ~w(cli dashboard mcp) do
    with :ok <- ChangeRequests.require_active(change_request),
         {:ok, attrs} <- answer_body(body) do
      Repo.transaction(fn ->
        change_request = ChangeRequests.lock_active(change_request)
        answer_locked(change_request, actor, item_id, attrs)
      end)
      |> tap(fn _ -> MergeQueue.run_scheduled() end)
      |> case do
        {:ok, answer} -> {:ok, Repo.preload(answer, :account_user)}
        {:error, reason} -> {:error, reason}
      end
    end
  end

  @bulk_kinds ~w(unmapped_area undriven_feature)

  @doc """
  Approves the items `item_ids` at `head` in one transaction, each with
  `note` (or nil), as `answer/4` would one by one, then recomputes the
  verdict once. Only `unmapped_area` and `undriven_feature` items can be
  approved together. It stores nothing when the change request is not
  active (`:not_active`), `head` is not current (`{:stale_head, head}`),
  any id is not an item at the head or not of those kinds (`:not_found`),
  any item already has an answer at the head (`:answered`), the
  orchestrator's limit refuses any of them (`{:orchestrator_forbidden,
  reason}`), or the note is invalid (`{:invalid_body, errors}`). Returns
  `{:ok, answers}`.
  """
  @spec approve_all(ChangeRequest.t(), actor(), String.t() | nil, [String.t()], String.t() | nil) ::
          {:ok, [Answer.t()]}
          | {:error,
             :not_active
             | :not_found
             | :answered
             | {:orchestrator_forbidden, Orchestrator.reason()}
             | {:stale_head, String.t() | nil}
             | {:invalid_body, DocumentErrors.errors()}}
  def approve_all(
        %ChangeRequest{} = change_request,
        %{account_user: %AccountUser{}, channel: "dashboard"} = actor,
        head,
        [_ | _] = item_ids,
        note
      ) do
    body = %{"head" => head, "answer" => "approve", "note" => note}

    with :ok <- ChangeRequests.require_active(change_request),
         {:ok, attrs} <- answer_body(body) do
      Repo.transaction(fn ->
        change_request
        |> ChangeRequests.lock_active()
        |> approve_all_locked(actor, Enum.uniq(item_ids), attrs)
      end)
      |> tap(fn _ -> MergeQueue.run_scheduled() end)
      |> case do
        {:ok, answers} -> {:ok, Repo.preload(answers, :account_user)}
        {:error, reason} -> {:error, reason}
      end
    end
  end

  defp approve_all_locked(change_request, actor, ids, attrs) do
    if attrs.head != change_request.head,
      do: Repo.rollback({:stale_head, change_request.head})

    verdict = Repo.get!(Verdict, change_request.id)

    items =
      Map.new(
        Items.build(
          verdict.reasons,
          Packet.claims(change_request),
          Packet.head_files(change_request)
        ),
        &{&1.id, &1}
      )

    unless Enum.all?(ids, &(items[&1] && items[&1].kind in @bulk_kinds)),
      do: Repo.rollback(:not_found)

    answered = current_answers(change_request)
    if Enum.any?(ids, &Map.has_key?(answered, &1)), do: Repo.rollback(:answered)

    selected = Enum.map(ids, &items[&1])
    check_orchestrator(change_request, actor, selected)
    digests = Packet.content_digests(change_request, verdict, selected)
    answers = Enum.map(ids, &store_answer(change_request, actor, items[&1], attrs, digests[&1]))
    ChangeRequests.recompute(change_request)
    answers
  end

  @max_reapply_ids 200

  @doc """
  Re-applies the earlier answers of items `item_ids` at `head` from a
  normalized body `{"head", "item_ids"}` (change-request-review "Re-apply
  earlier answers"): all or nothing, in one transaction under the change
  request's row lock. It checks the change request is `draft` or `open`
  (`:not_active`) first, then the body (`{:invalid_body, errors}`: `head`
  a SHA, `item_ids` 1 to 200 unique strings, no other key), then that
  `head` is current (`{:stale_head, head}`), then that every id is an
  item at the head whose `earlier_answer` is `reapplicable`
  (`{:invalid_body, errors}` with one error per refused id on
  `item_ids[<index>]` naming its `not_reapplicable_reason`), then that the
  orchestrator's limit allows every item (`{:orchestrator_forbidden,
  reason}`). Each item
  then gets an answer at the head with the earlier answer's `answer`,
  `option` and `note`, made by `actor`, with `reapplied_from` (see
  `GoodFlows.Review.Answer`), the item's content digest and the effects
  of `answer/4`; the verdict is recomputed once. Returns the answers in
  `item_ids` order.
  """
  @spec reapply(ChangeRequest.t(), actor(), term()) ::
          {:ok, [Answer.t()]}
          | {:error,
             :not_active
             | {:stale_head, String.t() | nil}
             | {:invalid_body, DocumentErrors.errors()}
             | {:orchestrator_forbidden, Orchestrator.reason()}}
  def reapply(
        %ChangeRequest{} = change_request,
        %{account_user: %AccountUser{}, channel: channel} = actor,
        body
      )
      when channel in ~w(cli dashboard) do
    with :ok <- ChangeRequests.require_active(change_request),
         {:ok, head, item_ids} <- reapply_body(body) do
      Repo.transaction(fn ->
        change_request
        |> ChangeRequests.lock_active()
        |> reapply_locked(actor, head, item_ids)
      end)
      |> tap(fn _ -> MergeQueue.run_scheduled() end)
      |> case do
        {:ok, answers} -> {:ok, Repo.preload(answers, :account_user)}
        {:error, reason} -> {:error, reason}
      end
    end
  end

  defp reapply_body(body) do
    spec =
      {:object,
       %{
         "head" => Params.sha_spec(),
         "item_ids" => {:list, {:string, min: 1}, min: 1, max: @max_reapply_ids}
       }}

    errors =
      case Shape.check(body, spec, []) do
        [] -> duplicate_ids(body["item_ids"])
        errors -> errors
      end

    if errors == [],
      do: {:ok, body["head"], body["item_ids"]},
      else: {:error, {:invalid_body, DocumentErrors.render(errors)}}
  end

  defp duplicate_ids(ids) do
    {errors, _seen} =
      ids
      |> Enum.with_index()
      |> Enum.reduce({[], MapSet.new()}, fn {id, index}, {errors, seen} ->
        if MapSet.member?(seen, id),
          do: {[{["item_ids", index], "is a duplicate of an earlier id"} | errors], seen},
          else: {errors, MapSet.put(seen, id)}
      end)

    Enum.reverse(errors)
  end

  defp reapply_locked(change_request, actor, head, item_ids) do
    if head != change_request.head, do: Repo.rollback({:stale_head, change_request.head})

    verdict = Repo.get!(Verdict, change_request.id)
    packet = Packet.build(change_request, verdict, %{}, earlier_answer_rows(change_request))
    items = Map.new(packet.items, &{&1.id, &1})

    errors =
      for {id, index} <- Enum.with_index(item_ids),
          message = reapply_error(items[id]),
          message != nil,
          into: %{},
          do: {"item_ids[#{index}]", [message]}

    if errors != %{}, do: Repo.rollback({:invalid_body, errors})

    selected = Enum.map(item_ids, &items[&1])
    check_orchestrator(change_request, actor, selected)
    digests = Packet.content_digests(change_request, verdict, selected)

    answers =
      for item <- selected do
        earlier = item.earlier_answer.answer

        store_answer(
          change_request,
          actor,
          item,
          %{head: head, answer: earlier.answer, option: earlier.option, note: earlier.note},
          digests[item.id],
          reapplied_from(earlier)
        )
      end

    ChangeRequests.recompute(change_request)
    answers
  end

  defp reapply_error(nil), do: "is not an item at the head; read the review packet again"

  defp reapply_error(%{earlier_answer: nil}),
    do: "has no earlier answer to re-apply; answer the item at the head instead"

  defp reapply_error(%{earlier_answer: %{reapplicable: true}}), do: nil

  defp reapply_error(%{earlier_answer: %{not_reapplicable_reason: reason}}),
    do: "is not re-applicable (#{reason}): #{reapply_hint(reason)}"

  defp reapply_hint("kind"),
    do: "answers to this item kind are never re-applied; answer the item at the head instead"

  defp reapply_hint("answer"),
    do: "only approve and choose answers are re-applied; answer the item at the head instead"

  defp reapply_hint("option_removed"),
    do: "the chosen option is no longer offered; choose again at the head"

  defp reapply_hint("answered_at_head"),
    do: "the item has already had an answer at this head; answer it directly instead"

  # The source of a re-applied answer: the answer it copied and its head,
  # and the person and time of the original decision, which a carried
  # answer takes from its `carried_from` (its membership and key are
  # already the original's).
  defp reapplied_from(%Answer{} = earlier) do
    answered_at =
      (earlier.carried_from && earlier.carried_from["answered_at"]) ||
        DateTime.to_iso8601(earlier.inserted_at)

    user_id =
      case earlier.account_user do
        %AccountUser{user_id: user_id} -> user_id
        _none -> nil
      end

    %{
      "answer_id" => earlier.id,
      "head" => earlier.head,
      "answered_by" => %{"user_id" => user_id, "key_id" => earlier.api_key_id},
      "answered_at" => answered_at
    }
  end

  @no_withdraw_kinds ~w(scenario_set_approval diff_set_weakened)

  @doc """
  Withdraws the current `approve` or `choose` answer to item `item_id` at `head`, from
  the dashboard, whoever gave it: it supersedes the answer with no
  successor (making any `open` task of it `stale`), records
  `answer_withdrawn` and recomputes the verdict. It stores nothing when
  the change request is not active (`:not_active`), `head` is not current
  (`{:stale_head, head}`), the item is not at the head or is a
  `scenario_set_approval` or `diff_set_weakened` item (`:not_found`), or
  its current answer at the head is not `approve` or `choose` (`:not_approved`).
  """
  @spec withdraw(ChangeRequest.t(), actor(), String.t(), String.t() | nil) ::
          {:ok, Answer.t()}
          | {:error, :not_active | :not_found | :not_approved | {:stale_head, String.t() | nil}}
  def withdraw(
        %ChangeRequest{} = change_request,
        %{account_user: %AccountUser{}, channel: "dashboard"} = actor,
        item_id,
        head
      ) do
    with :ok <- ChangeRequests.require_active(change_request) do
      Repo.transaction(fn ->
        change_request
        |> ChangeRequests.lock_active()
        |> withdraw_locked(actor, item_id, head)
      end)
      |> tap(fn _ -> MergeQueue.run_scheduled() end)
    end
  end

  defp withdraw_locked(change_request, actor, item_id, head) do
    if head != change_request.head, do: Repo.rollback({:stale_head, change_request.head})

    verdict = Repo.get!(Verdict, change_request.id)

    item =
      Enum.find(
        Items.build(
          verdict.reasons,
          Packet.claims(change_request),
          Packet.head_files(change_request)
        ),
        &(&1.id == item_id)
      )

    if item == nil or item.kind in @no_withdraw_kinds, do: Repo.rollback(:not_found)

    answer =
      change_request
      |> current_query()
      |> where([a], a.item_id == ^item_id)
      |> Repo.one()

    unless answer && answer.answer in ~w(approve choose), do: Repo.rollback(:not_approved)

    supersede(change_request, item_id, head, DateTime.utc_now())

    ProjectEvents.record(
      change_request.project_id,
      change_request.number,
      "answer_withdrawn",
      %{"item_id" => item_id, "kind" => item.kind, "head" => head, "answer" => answer.answer},
      actor
    )

    ChangeRequests.recompute(change_request)
    answer
  end

  # A `reject` or `request_change` note must not be only whitespace, as
  # for the scenario set rejection body.
  defp answer_body(body) do
    non_blank = is_map(body) and body["answer"] in ~w(reject request_change)

    spec =
      {:object,
       %{
         "head" => {:nullable, Params.sha_spec()},
         "answer" => {:enum, @answers},
         "option" => {:optional, {:string, min: 1, max: 1_024}},
         "note" =>
           {:optional, {:nullable, {:string, min: 1, max: @max_note_bytes, non_blank: non_blank}}}
       }}

    errors =
      case Shape.check(body, spec, []) do
        [] -> cross_errors(body)
        errors -> errors
      end

    if errors == [] do
      {:ok,
       %{
         head: body["head"],
         answer: body["answer"],
         option: body["option"],
         note: body["note"]
       }}
    else
      {:error, {:invalid_body, DocumentErrors.render(errors)}}
    end
  end

  defp cross_errors(%{"answer" => answer} = body) do
    option =
      cond do
        answer == "choose" and not Map.has_key?(body, "option") ->
          [{["option"], "is required for choose"}]

        answer != "choose" and Map.has_key?(body, "option") ->
          [{["option"], "is allowed only for choose"}]

        true ->
          []
      end

    note =
      if answer in ~w(reject request_change) and body["note"] == nil,
        do: [{["note"], "is required for #{answer}"}],
        else: []

    option ++ note
  end

  defp answer_locked(change_request, actor, item_id, attrs) do
    if attrs.head != change_request.head, do: Repo.rollback({:stale_head, change_request.head})

    verdict = Repo.get!(Verdict, change_request.id)
    claims = Packet.claims(change_request)

    item =
      verdict.reasons
      |> Items.build(claims, Packet.head_files(change_request))
      |> Enum.find(&(&1.id == item_id))

    if item == nil, do: Repo.rollback(:not_found)
    check_item_answer(item, attrs, claims)

    if item.kind in ~w(scenario_set_approval diff_set_weakened) do
      with {:error, reason} <- ScenarioSets.check_approver(change_request, actor.account_user),
           do: Repo.rollback(reason)
    end

    check_orchestrator(change_request, actor, [item])

    if item.kind == "scenario_set_approval" do
      [digest] = item.subject

      ScenarioSets.record_decision(change_request, actor, %{
        decision: attrs.answer,
        digest: digest,
        note: attrs.note
      })
    end

    digest = Packet.content_digests(change_request, verdict, [item])[item.id]
    answer = store_answer(change_request, actor, item, attrs, digest)

    if item.kind == "diff_set_weakened",
      do: record_diff_decision(change_request, verdict, claims, actor, answer)

    ChangeRequests.recompute(change_request)
    answer
  end

  # Rolls back when the actor is the project's orchestrator and the current
  # policy's `orchestrator.answer_reviews` refuses any of `items`.
  defp check_orchestrator(change_request, actor, items) do
    limits = Orchestrator.for_member(change_request.project_id, actor.account_user)

    for item <- items,
        {:error, reason} <- [Orchestrator.allow(limits, {:answer_reviews, Items.risk(item)})],
        do: Repo.rollback(reason)

    :ok
  end

  # Stores the answer with the item's content digest, supersedes the
  # item's earlier one at the head and records its events; the caller
  # recomputes the verdict.
  defp store_answer(change_request, actor, item, attrs, content_digest, reapplied_from \\ nil) do
    now = DateTime.utc_now()
    supersede(change_request, item.id, attrs.head, now)

    answer =
      Repo.insert!(%Answer{
        change_request_id: change_request.id,
        item_id: item.id,
        kind: item.kind,
        rule: item.rule,
        head: attrs.head,
        answer: attrs.answer,
        option: attrs.option,
        note: attrs.note,
        channel: actor.channel,
        account_user_id: actor.account_user.id,
        api_key_id: actor.api_key && actor.api_key.id,
        content_digest: content_digest,
        reapplied_from: reapplied_from
      })

    record_answer(change_request, answer, nil, actor)

    if answer.answer in ~w(reject request_change),
      do: create_task(change_request, answer, actor)

    answer
  end

  defp record_answer(change_request, answer, carried_from_head, actor) do
    ProjectEvents.record(
      change_request.project_id,
      change_request.number,
      "answer_recorded",
      %{
        "item_id" => answer.item_id,
        "kind" => answer.kind,
        "head" => answer.head,
        "answer" => answer.answer,
        "option" => answer.option,
        "note" => answer.note,
        "carried_from_head" => carried_from_head,
        "reapplied_from_head" => answer.reapplied_from && answer.reapplied_from["head"]
      },
      actor
    )
  end

  @carried_answers ~w(approve choose)
  @uncarried_kinds ~w(scenario_set_approval diff_set_weakened diff_only_set)

  @doc """
  Carries answers to the change request's head from its previous head
  (`change-request-review`: "Answers carry to a head with an identical
  diff" and "Answers carry across commits that touch only goodflows docs
  and ignored paths"). `facts` is the head's Git facts row for the
  current target branch, `verdict` the verdict being computed from `items`
  and `policy` the compiled policy it is computed with; the caller calls
  it in its recompute, under the change request's row lock, only once
  claims exist for the head, and before it resolves the verdict with the
  current answers.

  Nothing carries unless the row was not a `retarget` and its
  `previous_head` has Git facts for the same target branch. Then either
  both documents have the same `diff.patch_id`, or the head's commits
  after `previous_head` form a single-parent chain from it on the same
  merge base whose changed files, renamed-from paths included, all match
  `goodflows/changes/**`, `goodflows/specs/**` or the policy's
  `evidence.ignore_paths` and built-in ignore paths, and none matches a
  `paths` glob whose outcome is not `ignore`; this route works with or
  without `diff.patch_id`.

  Then each item of `items` gets a copy of the previous head's current
  answer to the same item id when that answer is `approve` or `choose`, its membership
  still exists, the item's kind is none of `scenario_set_approval`,
  `diff_set_weakened` and `diff_only_set`, its content digest equals the
  item's now (`GoodFlows.Review.Packet.content_digests/3`; an answer
  without one never carries), and no answer to the item was ever stored
  at the head. The copy has channel `carried`, the original's answer,
  option, note, membership, key and content digest, and `carried_from`
  (see `GoodFlows.Review.Answer`); each records `answer_recorded` with
  `carried_from_head`, its actor the key that reported `facts`.

  When the policy's `review.carry` is `unchanged_items` and the row was
  not a `retarget`, each item still unanswered at the head after that
  ("Answers carry to a new head when the item did not change") gets a
  copy, the same way, of its latest earlier answer (the packet's
  `earlier_answer`) when that answer passes the checks above, no answer
  to the item was stored after it, for `choose` its option is still
  offered, and each of the item's paths
  (`GoodFlows.Review.Packet.carry_inputs/3`) is unchanged: equal `blob`s
  in both heads' `diff.files`, or, without a blob on both, the answered
  head is an entry of the head's `commits`, the later entries follow it
  by first parents and none names the path, and the head's facts name it
  somewhere. While the policy's `code_review.cover_head` is true, this route
  skips `code_review` items. A call loads the Git facts of each distinct head at most
  once: the previous head's row the routes above loaded is reused, and
  the other answered heads' rows come in one query.
  """
  @spec carry(ChangeRequest.t(), Verdict.t(), [Items.item()], GitFacts.t(), Rules.policy()) ::
          :ok
  def carry(
        %ChangeRequest{} = change_request,
        %Verdict{} = verdict,
        items,
        %GitFacts{} = facts,
        policy
      ) do
    loaded = carry_previous(change_request, verdict, items, facts, policy)

    if policy.effective["review"]["carry"] == "unchanged_items",
      do:
        carry_unchanged(change_request, verdict, carried_unchanged(items, policy), facts, loaded)

    :ok
  end

  # With `cover_head` on, an approval past a failed code review lasts only
  # while the code stays the same, which the routes of the previous head check.
  defp carried_unchanged(items, policy) do
    if policy.effective["code_review"]["cover_head"],
      do: Enum.reject(items, &(&1.kind == "code_review")),
      else: items
  end

  # Returns the Git facts documents it loaded, `%{head => document | nil}`,
  # for the unchanged-items route to reuse.
  defp carry_previous(change_request, verdict, items, facts, policy) do
    if carry_source?(change_request, facts) do
      loaded = git_facts_documents(change_request, [facts.previous_head])

      carry_from_previous(
        change_request,
        verdict,
        items,
        facts,
        policy,
        loaded[facts.previous_head]
      )

      loaded
    else
      %{}
    end
  end

  defp carry_from_previous(change_request, verdict, items, facts, policy, %{} = previous) do
    with true <-
           same_patch_id?(previous, facts.document) or
             docs_only_since?(previous, facts.document, policy),
         [_ | _] = candidates <- carry_candidates(change_request, facts.previous_head, items) do
      digests =
        Packet.content_digests(change_request, verdict, Enum.map(candidates, &elem(&1, 0)))

      for {item, earlier} <- candidates,
          digests[item.id] == earlier.content_digest,
          do: store_carried(change_request, earlier, facts)
    end
  end

  defp carry_from_previous(_change_request, _verdict, _items, _facts, _policy, nil), do: :ok

  # The documents of the change request's Git facts rows for its current
  # target branch at each of `heads`, as `%{head => document | nil}`, in
  # one query (`GoodFlows.ChangeRequests.get_git_facts/2` per head).
  defp git_facts_documents(_change_request, []), do: %{}

  defp git_facts_documents(change_request, heads) do
    found =
      Repo.all(
        from f in GitFacts,
          where:
            f.change_request_id == ^change_request.id and f.head in ^heads and
              f.target_branch == ^change_request.target_branch,
          select: {f.head, f.document}
      )
      |> Map.new()

    Map.new(heads, &{&1, found[&1]})
  end

  # change-request-review "Answers carry to a new head when the item did
  # not change". Runs after the previous-head routes, so it sees only the
  # items still unanswered at the head.
  defp carry_unchanged(change_request, verdict, items, facts, loaded) do
    with true <- facts.head == change_request.head and facts.head_kind != "retarget",
         [_ | _] = candidates <- unchanged_candidates(change_request, items) do
      inputs =
        Packet.carry_inputs(change_request, verdict, Enum.map(candidates, &elem(&1, 0)))

      current = facts.document

      # The Git facts of each distinct answered head, loaded once: the
      # previous head's from carry_previous, the others in one query.
      heads = candidates |> Enum.map(&elem(&1, 1).head) |> Enum.uniq()

      answered =
        Map.merge(
          git_facts_documents(change_request, heads -- Map.keys(loaded)),
          Map.take(loaded, heads)
        )

      known =
        file_paths(
          current["diff"]["files"] ++ Enum.flat_map(current["commits"], & &1["changed_files"])
        )

      later = Map.new(answered, fn {head, _doc} -> {head, changed_after(current, head)} end)

      for {item, earlier} <- candidates,
          %{digest: digest, paths: paths, options: options} = inputs[item.id],
          digest == earlier.content_digest,
          earlier.answer != "choose" or earlier.option in (options || []),
          Enum.all?(
            paths,
            &path_unchanged?(&1, answered[earlier.head], current, later[earlier.head], known)
          ),
          do: store_carried(change_request, earlier, facts)
    end
  end

  # The items that may carry by the unchanged-items route, each with its
  # latest earlier answer (the packet's `earlier_answer`) when that answer
  # is `approve` or `choose` of a membership that still exists, records the
  # item's content, is the last answer ever stored to the item and no
  # answer to the item was ever stored at the head.
  defp unchanged_candidates(change_request, items) do
    items = Enum.reject(items, &(&1.kind in @uncarried_kinds))
    ids = Enum.map(items, & &1.id)
    earlier = earlier_answer_rows(change_request)
    last = last_stored(change_request, ids)

    for item <- items,
        {%Answer{} = answer, false} <- [earlier[item.id]],
        answer.kind == item.kind and answer.answer in @carried_answers,
        answer.account_user_id != nil and answer.content_digest != nil,
        DateTime.compare(last[item.id], answer.inserted_at) != :gt,
        do: {item, answer}
  end

  # When each of `ids` last had an answer stored, at any head, withdrawn
  # and replaced answers included.
  defp last_stored(change_request, ids) do
    Repo.all(
      from a in Answer,
        where: a.change_request_id == ^change_request.id and a.item_id in ^ids,
        group_by: a.item_id,
        select: {a.item_id, type(max(a.inserted_at), :utc_datetime_usec)}
    )
    |> Map.new()
  end

  # The paths the commits after `head` in the current head's `commits`
  # changed (`path` and `old_path`, merge commits included), or nil when
  # `head` is not an entry or a later entry's first parent is not the entry
  # before it.
  defp changed_after(current, head) do
    commits = current["commits"]

    with index when index != nil <- Enum.find_index(commits, &(&1["sha"] == head)),
         later = Enum.drop(commits, index + 1),
         true <- first_parent_chain?(head, later) do
      file_paths(Enum.flat_map(later, & &1["changed_files"]))
    else
      _other -> nil
    end
  end

  defp first_parent_chain?(_parent, []), do: true

  defp first_parent_chain?(parent, [%{"sha" => sha, "parents" => [parent | _]} | rest]),
    do: first_parent_chain?(sha, rest)

  defp first_parent_chain?(_parent, _commits), do: false

  # Equal blobs show a path unchanged and different blobs changed;
  # otherwise the first-parent commits after the answered head must not
  # name it, and some entry of the current facts must.
  defp path_unchanged?(path, answered, current, changed, known) do
    case {blob(answered, path), blob(current, path)} do
      {blob, blob} when is_binary(blob) ->
        true

      {a, b} when is_binary(a) and is_binary(b) ->
        false

      _other ->
        changed != nil and MapSet.member?(known, path) and not MapSet.member?(changed, path)
    end
  end

  defp blob(nil, _path), do: nil

  defp blob(document, path),
    do: Enum.find_value(document["diff"]["files"], &(&1["path"] == path && &1["blob"]))

  defp file_paths(files),
    do:
      for(
        file <- files,
        path <- [file["path"], file["old_path"]],
        is_binary(path),
        into: MapSet.new(),
        do: path
      )

  defp same_patch_id?(%{"diff" => %{"patch_id" => id}}, %{"diff" => %{"patch_id" => id}}),
    do: true

  defp same_patch_id?(_previous, _current), do: false

  defp docs_only_since?(previous, current, policy) do
    later =
      current["commits"]
      |> Enum.drop_while(&(&1["sha"] != previous["head"]))
      |> Enum.drop(1)

    excluded =
      Enum.map(~w(goodflows/changes/** goodflows/specs/**), &Glob.compile/1) ++
        Map.get(policy, :ignore, [])

    reviewed = for {_glob, outcome, regex} <- policy.globs, outcome != "ignore", do: regex
    files = Enum.flat_map(later, & &1["changed_files"])

    later != [] and previous["target"]["merge_base"] == current["target"]["merge_base"] and
      chain?(previous["head"], later) and Enum.all?(files, &FeatureIndex.ignored?(&1, excluded)) and
      not Enum.any?(files, &matches_any?(&1, reviewed))
  end

  defp chain?(_parent, []), do: true
  defp chain?(parent, [%{"sha" => sha, "parents" => [parent]} | rest]), do: chain?(sha, rest)
  defp chain?(_parent, _commits), do: false

  defp matches_any?(file, regexes) do
    paths = Enum.filter([file["path"], file["old_path"]], &is_binary/1)
    Enum.any?(for regex <- regexes, path <- paths, do: Glob.match?(regex, path))
  end

  defp carry_source?(change_request, facts),
    do:
      facts.head == change_request.head and facts.head_kind != "retarget" and
        facts.previous_head not in [nil, facts.head]

  # The items that may carry, each with the previous head's current
  # answer to it.
  defp carry_candidates(change_request, previous_head, items) do
    items = Enum.reject(items, &(&1.kind in @uncarried_kinds))
    ids = Enum.map(items, & &1.id)
    earlier = carriable_answers(change_request, previous_head, ids)
    answered = ever_answered(change_request, ids)

    for item <- items,
        answer = earlier[item.id],
        answer != nil and answer.kind == item.kind,
        not MapSet.member?(answered, item.id),
        do: {item, answer}
  end

  # The current `approve` and `choose` answers at `head` to `ids` whose
  # membership still exists and whose item content was recorded.
  defp carriable_answers(change_request, head, ids) do
    Repo.all(
      from a in Answer,
        where:
          a.change_request_id == ^change_request.id and a.head == ^head and
            is_nil(a.superseded_at) and a.item_id in ^ids and a.answer in @carried_answers,
        where: not is_nil(a.account_user_id) and not is_nil(a.content_digest)
    )
    |> Map.new(&{&1.item_id, &1})
  end

  # The items of `ids` with any answer ever stored at the current head,
  # withdrawn and replaced ones included.
  defp ever_answered(change_request, ids) do
    Repo.all(
      from a in Answer,
        where:
          a.change_request_id == ^change_request.id and a.head == ^change_request.head and
            a.item_id in ^ids,
        distinct: true,
        select: a.item_id
    )
    |> MapSet.new()
  end

  defp store_carried(change_request, %Answer{} = earlier, facts) do
    answered_at =
      (earlier.carried_from && earlier.carried_from["answered_at"]) ||
        DateTime.to_iso8601(earlier.inserted_at)

    answer =
      Repo.insert!(%Answer{
        change_request_id: change_request.id,
        item_id: earlier.item_id,
        kind: earlier.kind,
        rule: earlier.rule,
        head: change_request.head,
        answer: earlier.answer,
        option: earlier.option,
        note: earlier.note,
        channel: "carried",
        account_user_id: earlier.account_user_id,
        api_key_id: earlier.api_key_id,
        content_digest: earlier.content_digest,
        carried_from: %{
          "answer_id" => earlier.id,
          "head" => earlier.head,
          "answered_at" => answered_at,
          "push_key_id" => facts.api_key_id
        }
      })

    pusher = %{
      account_user: %AccountUser{id: facts.account_user_id},
      api_key: facts.api_key_id && %ApiKey{id: facts.api_key_id},
      channel: "carried"
    }

    record_answer(change_request, answer, earlier.head, pusher)
  end

  defp record_diff_decision(change_request, verdict, claims, actor, answer) do
    digest = verdict.scenarios["diff"]["digest"]

    decision =
      case answer.answer do
        "reject" ->
          %{decision: "reject", digest: digest, note: answer.note}

        "approve" ->
          answers = current_answers(change_request)

          if verdict.reasons
             |> Items.build(claims)
             |> Enum.filter(&(&1.kind == "diff_set_weakened"))
             |> Enum.all?(&(Map.get(answers, &1.id) == "approve")),
             do: %{decision: "approve", digest: digest, note: nil}
      end

    if decision,
      do: ScenarioSets.record_decision(change_request, actor, decision, "diff")

    :ok
  end

  defp check_item_answer(item, attrs, claims) do
    if attrs.answer not in item.answers,
      do: Repo.rollback({:invalid_body, %{"answer" => ["is not allowed for this item"]}})

    if attrs.answer == "choose" do
      [question_id] = item.subject
      question = Enum.find(claims["questions"], &(&1["id"] == question_id))

      if attrs.option not in question["options"],
        do:
          Repo.rollback({:invalid_body, %{"option" => ["must be one of the question's options"]}})
    end

    :ok
  end

  defp supersede(change_request, item_id, head, now) do
    earlier =
      from a in Answer,
        where:
          a.change_request_id == ^change_request.id and a.item_id == ^item_id and
            is_nil(a.superseded_at),
        select: a.id

    earlier =
      if head == nil,
        do: where(earlier, [a], is_nil(a.head)),
        else: where(earlier, [a], a.head == ^head)

    {_count, ids} = Repo.update_all(earlier, set: [superseded_at: now, updated_at: now])
    stale_tasks(ids, now)
  end

  defp stale_tasks([], _now), do: :ok

  defp stale_tasks(answer_ids, now) do
    Repo.update_all(
      from(t in Task, where: t.answer_id in ^answer_ids and t.state == "open"),
      set: [state: "stale", updated_at: now]
    )

    :ok
  end

  defp create_task(change_request, answer, actor) do
    task =
      Repo.insert!(%Task{
        change_request_id: change_request.id,
        answer_id: answer.id,
        item_id: answer.item_id,
        kind: answer.kind,
        answer: answer.answer,
        note: answer.note,
        head: answer.head,
        state: "open",
        created_by_account_user_id: answer.account_user_id
      })

    ProjectEvents.record(
      change_request.project_id,
      change_request.number,
      "task_created",
      %{
        "task_id" => task.id,
        "item_id" => task.item_id,
        "head" => task.head,
        "note" => task.note
      },
      actor
    )

    task
  end

  @doc """
  Supersedes every current `diff_set_weakened` and `diff_only_set` answer
  of the change request, at every head, and makes their `open` tasks
  `stale`. Called in the transaction that stores a diff version, before
  its recompute, so an answer given on one diff version never counts for
  another.
  """
  @spec supersede_diff_answers(ChangeRequest.t()) :: :ok
  def supersede_diff_answers(%ChangeRequest{id: id}) do
    now = DateTime.utc_now()

    {_count, ids} =
      Repo.update_all(
        from(a in Answer,
          where:
            a.change_request_id == ^id and a.kind in ~w(diff_set_weakened diff_only_set) and
              is_nil(a.superseded_at),
          select: a.id
        ),
        set: [superseded_at: now, updated_at: now]
      )

    stale_tasks(ids, now)
  end

  @doc """
  Makes every `open` task of the change request `stale`. Called in the
  `git-facts` transaction that sets a new head; each task keeps its head.
  """
  @spec stale_open_tasks(ChangeRequest.t()) :: :ok
  def stale_open_tasks(%ChangeRequest{id: id}) do
    Repo.update_all(
      from(t in Task, where: t.change_request_id == ^id and t.state == "open"),
      set: [state: "stale", updated_at: DateTime.utc_now()]
    )

    :ok
  end

  @doc """
  The change request's tasks oldest first. Param `"state"` (`open`,
  `stale` or `done`) filters; without it, `open` and `stale` tasks.
  """
  @spec list_tasks(ChangeRequest.t(), map()) :: {:ok, [Task.t()]} | {:error, Ecto.Changeset.t()}
  def list_tasks(%ChangeRequest{id: id}, params) do
    with {:ok, %{state: state}} <- task_params(params) do
      states = if state, do: [state], else: ~w(open stale)

      {:ok,
       Repo.all(
         from t in Task,
           where: t.change_request_id == ^id and t.state in ^states,
           order_by: [asc: t.inserted_at, asc: t.id],
           preload: [:created_by_account_user, :done_by_account_user]
       )}
    end
  end

  defp task_params(params) do
    {%{state: nil}, %{state: :string}}
    |> Ecto.Changeset.cast(params, [:state], empty_values: [])
    |> Ecto.Changeset.validate_inclusion(:state, Task.states())
    |> Ecto.Changeset.apply_action(:list)
  end

  @doc """
  Marks task `task_id` of the change request `done` by the actor's
  membership, recording `task_completed` with the actor. A
  `done` task is returned unchanged and records nothing; an unknown one is
  `:not_found`.
  """
  @spec complete_task(ChangeRequest.t(), actor(), String.t()) ::
          {:ok, Task.t()} | {:error, :not_found}
  def complete_task(
        %ChangeRequest{} = change_request,
        %{account_user: %AccountUser{}} = actor,
        task_id
      ) do
    if is_binary(task_id) and Regex.match?(@uuid, task_id) do
      Repo.transaction(fn -> complete_locked(change_request, actor, task_id) end)
      |> case do
        {:ok, task} ->
          {:ok,
           Repo.preload(task, [:created_by_account_user, :done_by_account_user], force: true)}

        {:error, reason} ->
          {:error, reason}
      end
    else
      {:error, :not_found}
    end
  end

  defp complete_locked(change_request, actor, task_id) do
    Repo.one!(from c in ChangeRequest, where: c.id == ^change_request.id, lock: "FOR UPDATE")

    task =
      Repo.one(
        from t in Task,
          where: t.change_request_id == ^change_request.id and t.id == ^task_id,
          lock: "FOR UPDATE"
      ) || Repo.rollback(:not_found)

    if task.state == "done" do
      task
    else
      task =
        task
        |> Ecto.Changeset.change(
          state: "done",
          done_by_account_user_id: actor.account_user.id,
          done_at: DateTime.utc_now()
        )
        |> Repo.update!()

      ProjectEvents.record(
        change_request.project_id,
        change_request.number,
        "task_completed",
        %{"task_id" => task.id, "item_id" => task.item_id},
        actor
      )

      task
    end
  end
end
