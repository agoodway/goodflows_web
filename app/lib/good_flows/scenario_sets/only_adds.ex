defmodule GoodFlows.ScenarioSets.OnlyAdds do
  @moduledoc """
  Whether a `qa-scenarios.md` file only adds scenarios to a reference
  file (qa-scenario-sets: *A set only adds scenarios when everything
  approved stays the same* and *Added scenarios cover requirements of the
  reference version*). Both the change approval credit of an intent
  upload and the archive push call `check/2`, so the two answer alike for
  the same pair of files.

  The reference is the `qa-scenarios.md` of a stored change version, read
  with that version's spec deltas. The answer comes from the bytes of the
  two files alone, never from a section digest a client sent:

  - a file byte-equal to the reference adds nothing, whatever it holds;
  - otherwise both must be intent sets whose front matter parses
    (`GoodFlows.ScenarioSets.Document.check_content/1`), equal as parsed
    values except `scenarios`;
  - every reference entry keeps its id (in string form), name, priority
    and covers, in the same relative order; further entries are added;
  - each added scenario has `covers`, and each entry names a requirement
    under the `## ADDED Requirements` or `## MODIFIED Requirements` heading
    of the version's delta for that capability, and the entry's
    `scenario`, when it has one, names a `#### Scenario:` of it;
  - every scenario has exactly one section in its file, split as the
    dashboard splits them (`GoodFlows.ScenarioSets.Sections`), and no
    added section lies inside another scenario's section;
  - each body, read as text and top-level sections in turn, matches the
    reference's piece for piece once the added sections are dropped and
    the text on either side joined, ignoring spaces, tabs, carriage
    returns and newlines at the end of each piece.

  Refusals name the first condition that failed and at most a scenario
  id, never other text of the files, so callers can word them for a
  person (`t:reason/0`).
  """

  alias GoodFlows.ScenarioSets.{Document, Sections}
  alias GoodFlows.StoredChanges.Validator

  @typedoc """
  Why a file does not only add scenarios: it, or the reference, is not a
  parsable intent set; a front matter value other than `scenarios`
  changed; an approved scenario's entry changed, is missing, or the
  approved entries are reordered; an added scenario covers no
  requirement of the reference's deltas; the reference, or the file, does
  not give each scenario exactly one section; an added section is nested
  in another; the approved sections are no longer in their order; an
  approved section's text changed; or text outside the added sections
  changed.
  """
  @type reason ::
          :not_an_intent_set
          | :reference_not_an_intent_set
          | :front_matter_changed
          | {:approved_scenario_changed, String.t()}
          | {:approved_scenario_missing, String.t()}
          | :approved_scenarios_reordered
          | {:added_scenario_uncovered, String.t()}
          | :reference_unsplittable
          | {:sections_unsplittable, String.t()}
          | {:added_scenario_nested, String.t()}
          | :approved_sections_moved
          | {:approved_section_changed, String.t()}
          | :text_changed

  @doc """
  Checks `content` against the reference version's `files` (its
  `qa-scenarios.md` and `specs/<capability>/spec.md` deltas). Returns the
  ids of the added scenarios in the set's order, `[]` for a byte-equal
  file, or why the file does not only add scenarios.
  """
  @spec check(String.t(), %{String.t() => String.t()}) :: {:ok, [String.t()]} | {:error, reason()}
  def check(content, files) when is_binary(content) and is_map(files) do
    reference = files["qa-scenarios.md"]

    if content == reference do
      {:ok, []}
    else
      only_adds(content, reference, files)
    end
  end

  defp only_adds(content, reference, files) do
    with {:ok, new_fm} <- intent_set(content, :not_an_intent_set),
         {:ok, ref_fm} <- intent_set(reference, :reference_not_an_intent_set),
         :ok <- same_front_matter(new_fm, ref_fm),
         {:ok, added} <- added_entries(entries(new_fm), entries(ref_fm)),
         :ok <- covered(added, Validator.delta_requirements(files)),
         added_ids = Enum.map(added, & &1["id"]),
         {:ok, ref_spans} <- one_section_each(reference, ids(ref_fm), :reference),
         {:ok, new_spans} <- one_section_each(content, ids(new_fm), :file),
         :ok <- not_nested(added_ids, new_spans),
         :ok <-
           same_pieces(
             pieces(content, new_spans, added_ids),
             pieces(reference, ref_spans, [])
           ) do
      {:ok, added_ids}
    end
  end

  defp intent_set(text, reason) when is_binary(text) do
    case Document.check_content(text) do
      {:ok, %{"source" => "intent"} = front_matter} -> {:ok, front_matter}
      _other -> {:error, reason}
    end
  end

  defp intent_set(_missing, reason), do: {:error, reason}

  defp same_front_matter(new_fm, ref_fm) do
    if Map.delete(new_fm, "scenarios") == Map.delete(ref_fm, "scenarios"),
      do: :ok,
      else: {:error, :front_matter_changed}
  end

  defp entries(front_matter),
    do:
      Enum.map(
        front_matter["scenarios"],
        &Map.update!(&1, "id", fn id -> Document.id_string(id) end)
      )

  defp ids(front_matter), do: Enum.map(entries(front_matter), & &1["id"])

  defp added_entries(new, ref) do
    by_id = Map.new(new, &{&1["id"], &1})
    ref_ids = Enum.map(ref, & &1["id"])

    changed =
      Enum.find_value(ref, fn entry ->
        case Map.fetch(by_id, entry["id"]) do
          :error -> {:approved_scenario_missing, entry["id"]}
          {:ok, ^entry} -> nil
          {:ok, _other} -> {:approved_scenario_changed, entry["id"]}
        end
      end)

    kept = for entry <- new, entry["id"] in ref_ids, do: entry["id"]

    cond do
      changed != nil -> {:error, changed}
      kept != ref_ids -> {:error, :approved_scenarios_reordered}
      true -> {:ok, Enum.reject(new, &(&1["id"] in ref_ids))}
    end
  end

  defp covered(added, requirements) do
    case Enum.find(added, &(not covers_delta?(&1["covers"], requirements))) do
      nil -> :ok
      entry -> {:error, {:added_scenario_uncovered, entry["id"]}}
    end
  end

  defp covers_delta?([_first | _rest] = covers, requirements) do
    Enum.all?(covers, fn cover ->
      case get_in(requirements, [cover["capability"], cover["requirement"]]) do
        nil -> false
        scenarios -> not Map.has_key?(cover, "scenario") or cover["scenario"] in scenarios
      end
    end)
  end

  defp covers_delta?(_none, _requirements), do: false

  defp one_section_each(text, ids, which) do
    spans = Sections.spans(text, ids)

    case Enum.find(ids, &(not match?([_one], Map.get(spans, &1)))) do
      nil -> {:ok, Map.new(spans, fn {id, [span]} -> {id, span} end)}
      _id when which == :reference -> {:error, :reference_unsplittable}
      id -> {:error, {:sections_unsplittable, id}}
    end
  end

  defp not_nested(added_ids, spans) do
    nested =
      Enum.find(added_ids, fn id ->
        {start, _length} = spans[id]

        Enum.any?(spans, fn {other, {other_start, other_length}} ->
          other != id and other_start < start and start < other_start + other_length
        end)
      end)

    if nested, do: {:error, {:added_scenario_nested, nested}}, else: :ok
  end

  # The body after the front matter as text and top-level sections in
  # turn, `[text, {id, section}, text, ...]`, with the sections of
  # `dropped` cut out and the text on either side joined.
  defp pieces(text, spans, dropped) do
    body_start = Sections.body_start(text)

    {pieces, at} =
      spans
      |> Enum.sort_by(fn {_id, {start, _length}} -> start end)
      |> Enum.reduce({[], body_start}, fn {id, {start, length}}, {pieces, at} ->
        cond do
          start < at ->
            {pieces, at}

          id in dropped ->
            {[slice(text, at, start) | pieces], start + length}

          true ->
            {[{id, slice(text, start, start + length)}, slice(text, at, start) | pieces],
             start + length}
        end
      end)

    [slice(text, at, byte_size(text)) | pieces]
    |> Enum.reverse()
    |> join_text()
  end

  defp slice(text, from, to), do: binary_part(text, from, to - from)

  # The text before a dropped section and the text after it are collected
  # apart; this joins adjacent texts.
  defp join_text(pieces) do
    pieces
    |> Enum.chunk_by(&is_binary/1)
    |> Enum.flat_map(fn
      [text | _rest] = texts when is_binary(text) -> [Enum.join(texts)]
      sections -> sections
    end)
  end

  defp same_pieces(new, ref) do
    section_ids = fn pieces -> for {id, _section} <- pieces, do: id end

    if section_ids.(new) != section_ids.(ref) do
      {:error, :approved_sections_moved}
    else
      new
      |> Enum.zip(ref)
      |> Enum.find_value(:ok, &piece_changed/1)
    end
  end

  defp piece_changed({{id, a}, {id, b}}),
    do: if(trim_end(a) != trim_end(b), do: {:error, {:approved_section_changed, id}})

  defp piece_changed({a, b}), do: if(trim_end(a) != trim_end(b), do: {:error, :text_changed})

  defp trim_end(bytes), do: binary_part(bytes, 0, kept(bytes, byte_size(bytes)))

  defp kept(_bytes, 0), do: 0

  defp kept(bytes, n) do
    if :binary.at(bytes, n - 1) in [?\s, ?\t, ?\r, ?\n], do: kept(bytes, n - 1), else: n
  end
end
