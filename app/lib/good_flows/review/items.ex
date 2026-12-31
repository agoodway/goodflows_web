defmodule GoodFlows.Review.Items do
  @moduledoc """
  Turns a stored verdict's reasons into review packet items (design D1),
  and resolves a `needs_review` verdict with the answers at the head
  (design D2), blocking it while an item has a current `request_change` or
  `reject` answer. Pure: it reads only its arguments.

  Every `needs_review` reason gives one item, of the kind fixed by its
  rule (`@kinds`), except `open_items`, which is split into one `question`
  item per claims question (subject `[question id]`) and one `open_item`
  per `left_open` entry (subject `[index, risk]`, the index as a decimal
  string). A `scenario_set_approval` reason (outcome `pending`) is an item
  only when its subject names a digest. Every other `pending` and
  `blocked` reason is context only.

  An item's `id` is `<rule>:<digest>`, the digest being the lowercase hex
  SHA-256 of the canonical JSON of its subject
  (`GoodFlows.JsonDocument.digest/1`), so the same rule and subject give
  the same `id` at every head. A `sensitive_path` item is keyed on file
  content instead (`keys/2`): its digest input is `[glob | keys]`.
  """

  alias GoodFlows.JsonDocument

  @kinds %{
    "diff_only_set" => "diff_only_set",
    "diff_set_weakened" => "diff_set_weakened",
    "spec_gap" => "spec_gap",
    "one_way_door" => "one_way_door",
    "unmapped_area" => "unmapped_area",
    "undriven_feature" => "undriven_feature",
    "should_failed" => "failed_scenario",
    "should_not_run" => "not_run",
    "proof_below_minimum" => "unproven_claim",
    "path_match" => "sensitive_path",
    "max_changed_files" => "size",
    "max_changed_lines" => "size",
    "merge_conflict_resolved" => "merge_conflict_resolved",
    "code_review_needs_person" => "code_review"
  }

  @item_kinds ~w(scenario_set_approval diff_only_set diff_set_weakened failed_scenario not_run
                 spec_gap one_way_door unproven_claim open_item question sensitive_path size
                 unmapped_area undriven_feature merge_conflict_resolved code_review)

  @clearing ~w(approve choose)
  @requesting ~w(request_change reject)

  @typedoc "One packet item, before its data and answer are attached."
  @type item :: %{
          id: String.t(),
          kind: String.t(),
          rule: String.t(),
          subject: [String.t()],
          message: String.t(),
          answers: [String.t()]
        }

  @doc "Every item kind."
  @spec kinds() :: [String.t()]
  def kinds, do: @item_kinds

  @doc "The answer kinds an item of `kind` allows."
  @spec answers(String.t()) :: [String.t()]
  def answers("scenario_set_approval"), do: ["approve", "reject"]
  def answers("diff_set_weakened"), do: ["approve", "reject"]
  def answers("question"), do: ["choose", "request_change"]
  def answers(_kind), do: ["approve", "request_change"]

  @doc """
  Whether an item is risky or ordinary to the review policy's
  `orchestrator.answer_reviews`. A `merge_conflict_resolved` item is risky
  when its subject names a policy glob rather than a feature.
  """
  @spec risk(%{:kind => String.t(), :subject => [String.t()], optional(atom()) => term()}) ::
          :ordinary | :risky
  def risk(%{kind: kind}) when kind in ~w(sensitive_path one_way_door question code_review),
    do: :risky

  def risk(%{kind: "merge_conflict_resolved", subject: ["feature:" <> _id | _]}), do: :ordinary
  def risk(%{kind: "merge_conflict_resolved"}), do: :risky
  def risk(_item), do: :ordinary

  @doc """
  The items of `reasons` (in reason order), with the claims front matter
  at the head (or nil) to split `open_items` and the head's `diff.files`
  (or nil) to key `sensitive_path` items.
  """
  @spec build([map()], map() | nil, [map()] | nil) :: [item()]
  def build(reasons, claims, files \\ nil),
    do: Enum.flat_map(reasons, &items(&1, claims || %{}, files || []))

  defp items(%{"rule" => "scenario_set_approval", "subject" => [_digest]} = reason, _claims, _),
    do: [item(reason, "scenario_set_approval", reason["subject"])]

  defp items(%{"outcome" => "needs_review", "rule" => "open_items"} = reason, claims, _files) do
    questions = for q <- claims["questions"] || [], do: item(reason, "question", [q["id"]])

    open =
      for {entry, index} <- Enum.with_index(claims["left_open"] || []),
          do: item(reason, "open_item", [Integer.to_string(index), entry["risk"]])

    questions ++ open
  end

  defp items(%{"outcome" => "needs_review", "rule" => "path_match"} = reason, _claims, files) do
    [glob | matched] = subject = reason["subject"]
    [item(reason, "sensitive_path", subject, [glob | keys(matched, files)])]
  end

  defp items(%{"outcome" => "needs_review", "rule" => rule} = reason, _claims, _files) do
    case Map.fetch(@kinds, rule) do
      {:ok, kind} -> [item(reason, kind, reason["subject"])]
      :error -> []
    end
  end

  defp items(_reason, _claims, _files), do: []

  @doc """
  The keys of a `sensitive_path` item whose matched paths are `matched`,
  given the head's `diff.files`: each file whose `path` or `old_path` is
  matched gives its `blob_key/1` when it has a `blob`, else its matched
  paths. Distinct and sorted; with no blob they are exactly `matched`.
  """
  @spec keys([String.t()], [map()]) :: [String.t() | map()]
  def keys(matched, files) do
    set = MapSet.new(matched)

    keys =
      for file <- files,
          paths = Enum.filter([file["path"], file["old_path"]], &MapSet.member?(set, &1)),
          paths != [],
          key <- if(file["blob"], do: [blob_key(file["blob"])], else: paths),
          do: key

    (keys ++ paths_no_file_names(matched, files)) |> Enum.uniq() |> Enum.sort()
  end

  defp paths_no_file_names(matched, files) do
    named =
      for file <- files, path <- [file["path"], file["old_path"]], into: MapSet.new(), do: path

    Enum.reject(matched, &MapSet.member?(named, &1))
  end

  @doc """
  The key of a file `blob` in a `sensitive_path` item: an object, so no
  path (a string) can equal it.
  """
  @spec blob_key(String.t()) :: map()
  def blob_key(blob), do: %{"blob" => blob}

  defp item(reason, kind, subject, digest_input \\ nil) do
    %{
      id: id(reason["rule"], digest_input || subject),
      kind: kind,
      rule: reason["rule"],
      subject: subject,
      message: reason["message"],
      answers: answers(kind)
    }
  end

  @doc "The item id of `rule` and `subject`."
  @spec id(String.t(), list()) :: String.t()
  def id(rule, subject),
    do: rule <> ":" <> Base.encode16(JsonDocument.digest(subject), case: :lower)

  @doc """
  The `pending` and `blocked` reasons that are not items, as
  `{pending, blocked}`.
  """
  @spec context([map()]) :: {[map()], [map()]}
  def context(reasons) do
    reasons
    |> Enum.reject(&match?(%{"rule" => "scenario_set_approval", "subject" => [_digest]}, &1))
    |> Enum.filter(&(&1["outcome"] in ~w(pending blocked)))
    |> Enum.split_with(&(&1["outcome"] == "pending"))
  end

  @doc """
  Resolves the computed verdict `state` with the current answers at the
  head (`%{item_id => answer}`): a `needs_review` verdict whose every item
  has `approve` or `choose` is `mergeable`, and one with any item answered
  `request_change` or `reject` is `blocked`; any other state is kept.
  Returns the state and `%{"items" => n, "cleared" => n,
  "requested_changes" => n}`. A `scenario_set_approval` answer clears and
  requests nothing itself.
  """
  @spec resolve(String.t(), [item()], %{String.t() => String.t()}) :: {String.t(), map()}
  def resolve(state, items, answers) do
    reviewable = Enum.reject(items, &(&1.kind == "scenario_set_approval"))
    cleared = Enum.count(reviewable, &(Map.get(answers, &1.id) in @clearing))
    requested = Enum.count(reviewable, &(Map.get(answers, &1.id) in @requesting))

    state =
      cond do
        state != "needs_review" -> state
        cleared == length(reviewable) -> "mergeable"
        requested > 0 -> "blocked"
        true -> state
      end

    {state, %{"items" => length(items), "cleared" => cleared, "requested_changes" => requested}}
  end
end
