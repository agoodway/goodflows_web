defmodule GoodFlows.Review.Packet do
  @moduledoc """
  Builds a change request's review packet from its stored verdict (design
  D1): the header (`number`, `head`, `base`, `policy_version`, `verdict`
  and `passed`), the `pending` and `blocked` reasons as context, and one
  item per reason that needs a person, each with its `data`, allowed
  `answers` and current `answer` at the head.

  Item data comes only from inputs stored for the head: the claims front
  matter (hunks come only from its `decisions`), the Git facts, the
  scenario set versions, the counted verify runs, the outline of the code
  review a person decides on and the feature index version the verdict used. Artifact GET URLs are presigned on every build
  and expire after 15 minutes; an artifact whose object retention
  deleted has `expired` true and no URL, and without object storage `url`
  is nil.
  """
  import Ecto.Query

  alias GoodFlows.Caches.ObjectStore
  alias GoodFlows.ChangeRequests
  alias GoodFlows.ChangeRequests.{ChangeRequest, Verdict}
  alias GoodFlows.CodeReviews
  alias GoodFlows.FeatureIndex
  alias GoodFlows.FeatureIndex.Version, as: IndexVersion
  alias GoodFlows.JsonDocument
  alias GoodFlows.MergeLeases
  alias GoodFlows.Projects.Project
  alias GoodFlows.Repo
  alias GoodFlows.Review.{Answer, Items}
  alias GoodFlows.ReviewPolicies
  alias GoodFlows.ReviewPolicies.{Document, Glob}
  alias GoodFlows.ScenarioSets
  alias GoodFlows.ScenarioSets.Document, as: SetDocument
  alias GoodFlows.VerifyRuns.{Artifact, Run}

  @url_ttl_seconds 900

  @typedoc "A packet, ready to render."
  @type t :: map()

  @doc "The claims front matter at the change request's head, or nil."
  @spec claims(ChangeRequest.t()) :: map() | nil
  def claims(%ChangeRequest{head: nil}), do: nil

  def claims(%ChangeRequest{} = change_request) do
    case ChangeRequests.get_claims(change_request, change_request.head) do
      {:ok, claims} -> claims.front_matter
      {:error, :not_found} -> nil
    end
  end

  @doc "The `diff.files` of the Git facts at the change request's head, or nil."
  @spec head_files(ChangeRequest.t()) :: [map()] | nil
  def head_files(%ChangeRequest{} = change_request) do
    case facts(change_request) do
      nil -> nil
      facts -> facts["diff"]["files"]
    end
  end

  @typedoc """
  Each item's latest earlier answer, by item id: the most recently stored
  current answer to it at a head other than the packet's, and whether any
  answer to the item was ever stored at the packet's head.
  """
  @type earlier :: %{String.t() => {Answer.t(), boolean()}}

  @doc """
  Builds the packet of `change_request` from its stored `verdict`, the
  current answers at the head (`%{item_id => answer}`) and the earlier
  answers (`t:earlier/0`).

  Every item gets `earlier_answer`: nil without an earlier answer, else
  the answer, whether it can be re-applied (`reapplicable`, and otherwise
  `not_reapplicable_reason`: `kind`, `answer`, `option_removed` or
  `answered_at_head`, the first that fails), `changed_since` and
  `content_changed`. `changed_since` is nil unless the earlier answer's
  head is a commit of the head's Git facts; then it has the number of
  later `commits`, the item's `item_paths` (an `open_item`'s location
  without a `:<line>` or `:<line>-<line>` suffix, a `sensitive_path`
  item's matched paths, else nil) and `item_paths_changed`, whether the
  later commits changed any of them (`path` or `old_path`), nil without
  item paths or for an `open_item` location the facts never name.
  `content_changed` compares the item's content digest with the one
  recorded on the earlier answer, nil when none was recorded. The later
  commits' paths are computed once per distinct earlier head.
  """
  @spec build(ChangeRequest.t(), Verdict.t(), %{String.t() => Answer.t()}, earlier()) :: t()
  def build(%ChangeRequest{} = change_request, %Verdict{} = verdict, answers, earlier \\ %{}) do
    inputs = inputs(change_request, verdict)
    facts = inputs.facts
    {pending, blocked} = Items.context(verdict.reasons)
    changes = changes(facts, earlier)

    items =
      for item <- Items.build(verdict.reasons, inputs.claims, diff_files(inputs)) do
        data = data(item, inputs)
        digest = content_digest_of(item, data, inputs)

        Map.merge(item, %{
          data: data,
          answer: Map.get(answers, item.id),
          earlier_answer: earlier_answer(item, data, digest, Map.get(earlier, item.id), changes)
        })
      end

    %{
      number: change_request.number,
      head: change_request.head,
      base:
        facts && %{branch: facts["target"]["branch"], merge_base: facts["target"]["merge_base"]},
      policy_version: verdict.policy_version,
      verdict: verdict.state,
      passed: passed(verdict),
      pending: Enum.map(pending, &context_entry/1),
      blocked: Enum.map(blocked, &context_entry/1),
      items: items
    }
  end

  @uncarried_kinds ~w(scenario_set_approval diff_set_weakened diff_only_set)

  @doc """
  The content digest of each of `items` (built from `verdict`'s reasons)
  at the change request's head, as `%{item_id => digest}`: the SHA-256 of
  the canonical JSON of the item's message and data, leaving out the data
  that only records which run, scenario set version, feature index
  version or policy produced it, and presigned URLs (`@provenance`). An
  item whose message or remaining data changes gets another digest.
  `scenario_set_approval`, `diff_set_weakened` and `diff_only_set` items
  never carry an answer, so their digest is nil.

  A `sensitive_path` item whose matched files have no `blob` digests its
  data as shown. When any has one, each file with a `blob` gives its
  `blob`, `additions` and `deletions` instead of its paths, the
  `decisions` on its matched paths name its blob key
  (`GoodFlows.Review.Items.blob_key/1`) instead of the path (a path that
  is one file's `path` and another's `old_path` takes the key of the file
  whose `path` it is), and the files are ordered by key, then additions
  and deletions; `status` is never part of it.
  """
  @spec content_digests(ChangeRequest.t(), Verdict.t(), [Items.item()]) ::
          %{String.t() => binary() | nil}
  def content_digests(%ChangeRequest{} = change_request, %Verdict{} = verdict, items) do
    inputs = inputs(change_request, verdict)
    Map.new(items, &{&1.id, content_digest(&1, inputs)})
  end

  @doc """
  What the unchanged-items carry route (`GoodFlows.Review.carry/5`) needs
  of each of `items` at the change request's head, as `%{item_id =>
  %{digest, paths, options}}`: the content digest (`content_digests/3`),
  the item's paths and the options a `question` item offers (nil for
  other kinds).

  The paths are an `open_item`'s `location` without a `:<line>` or
  `:<line>-<line>` suffix, an `unmapped_area` item's subject paths, an
  `undriven_feature` item's `data.paths`, and a `sensitive_path` item's
  path keys (`GoodFlows.Review.Items.keys/2`; its blob keys are pinned by
  its id and content, so they are left out). Every other kind has none.
  """
  @spec carry_inputs(ChangeRequest.t(), Verdict.t(), [Items.item()]) ::
          %{String.t() => %{digest: binary() | nil, paths: [String.t()], options: list() | nil}}
  def carry_inputs(%ChangeRequest{} = change_request, %Verdict{} = verdict, items) do
    inputs = inputs(change_request, verdict)

    Map.new(items, fn item ->
      data = data(item, inputs)

      {item.id,
       %{
         digest: content_digest_of(item, data, inputs),
         paths: carry_paths(item, data, inputs),
         options: data[:options]
       }}
    end)
  end

  defp carry_paths(%{kind: "open_item"} = item, data, _inputs), do: item_paths(item, data) || []

  defp carry_paths(%{kind: "sensitive_path", subject: [_glob | matched]}, _data, inputs),
    do: for(key <- Items.keys(matched, diff_files(inputs)), is_binary(key), do: key)

  defp carry_paths(%{kind: "unmapped_area", subject: paths}, _data, _inputs), do: paths
  defp carry_paths(%{kind: "undriven_feature"}, %{paths: paths}, _inputs), do: paths
  defp carry_paths(_item, _data, _inputs), do: []

  @provenance %{
    "failed_scenario" => [:digest, :run_id, :commit, :artifacts],
    "not_run" => [:digest, :run_id],
    "spec_gap" => [:digest, :version],
    "unmapped_area" => [:feature_index_version]
  }

  defp content_digest(item, inputs), do: content_digest_of(item, data(item, inputs), inputs)

  defp content_digest_of(%{kind: kind}, _data, _inputs) when kind in @uncarried_kinds, do: nil

  defp content_digest_of(item, data, inputs) do
    data = item |> content(data, inputs) |> Map.drop(Map.get(@provenance, item.kind, []))
    JsonDocument.digest(%{"message" => item.message, "data" => data})
  end

  # change-request-review "Sensitive path items are keyed on file content".
  defp content(%{kind: "sensitive_path", subject: [_glob | matched]}, data, inputs) do
    matched = MapSet.new(matched)

    entries =
      for file <- diff_files(inputs),
          MapSet.member?(matched, file["path"]) or MapSet.member?(matched, file["old_path"]),
          do: file

    if Enum.any?(entries, & &1["blob"]) do
      keys = path_keys(entries, matched)

      files =
        entries
        |> Enum.map(&content_entry/1)
        |> Enum.sort_by(&{entry_key(&1), &1.additions, &1.deletions})

      decisions = Enum.map(data.decisions, &%{&1 | path: Map.get(keys, &1.path, &1.path)})
      %{data | files: files, decisions: decisions}
    else
      data
    end
  end

  defp content(_item, data, _inputs), do: data

  defp content_entry(%{"blob" => blob} = file) when is_binary(blob),
    do: %{blob: blob, additions: file["additions"], deletions: file["deletions"]}

  defp content_entry(file),
    do: %{
      path: file["path"],
      old_path: Map.get(file, "old_path"),
      additions: file["additions"],
      deletions: file["deletions"]
    }

  defp entry_key(%{blob: blob}), do: Items.blob_key(blob)
  defp entry_key(%{path: path}), do: path

  defp path_keys(entries, matched) do
    key = fn file, path -> if file["blob"], do: Items.blob_key(file["blob"]), else: path end

    keys_by_old_path =
      for file <- entries,
          path = file["old_path"],
          MapSet.member?(matched, path),
          into: %{},
          do: {path, key.(file, path)}

    keys_by_path = Map.new(entries, &{&1["path"], key.(&1, &1["path"])})

    path_over_old_path(keys_by_old_path, keys_by_path)
  end

  defp path_over_old_path(keys_by_old_path, keys_by_path),
    do: Map.merge(keys_by_old_path, keys_by_path)

  # The earlier answer of an item (change-request-review "Items show their
  # latest earlier answer"), or nil without one.
  defp earlier_answer(_item, _data, _digest, nil, _changes), do: nil

  defp earlier_answer(item, data, digest, {%Answer{} = answer, answered_at_head}, changes) do
    reason = not_reapplicable_reason(item, data, answer, answered_at_head)

    %{
      answer: answer,
      reapplicable: reason == nil,
      not_reapplicable_reason: reason,
      changed_since: changed_since(item, data, Map.get(changes.by_head, answer.head), changes),
      content_changed: answer.content_digest && digest != answer.content_digest
    }
  end

  defp not_reapplicable_reason(item, data, answer, answered_at_head) do
    cond do
      item.kind in @uncarried_kinds ->
        "kind"

      answer.answer not in ~w(approve choose) ->
        "answer"

      answer.answer == "choose" and answer.option not in (data[:options] || []) ->
        "option_removed"

      answered_at_head ->
        "answered_at_head"

      true ->
        nil
    end
  end

  defp changed_since(_item, _data, nil, _changes), do: nil

  defp changed_since(item, data, {count, changed}, changes) do
    paths = item_paths(item, data)

    paths_changed =
      cond do
        paths == nil -> nil
        item.kind == "open_item" and not MapSet.member?(changes.known, hd(paths)) -> nil
        true -> Enum.any?(paths, &MapSet.member?(changed, &1))
      end

    %{commits: count, item_paths: paths, item_paths_changed: paths_changed}
  end

  defp item_paths(%{kind: "open_item"}, %{location: location}) when is_binary(location),
    do: [Regex.replace(~r/:\d+(-\d+)?\z/, location, "")]

  defp item_paths(%{kind: "sensitive_path", subject: [_glob | matched]}, _data), do: matched
  defp item_paths(_item, _data), do: nil

  # For each distinct head of `earlier` that is a commit of the head's Git
  # facts, the number of later commits and the paths they changed
  # (`path` and `old_path`), plus every path the facts name (`known`).
  defp changes(nil, _earlier), do: %{by_head: %{}, known: MapSet.new()}

  defp changes(facts, earlier) do
    commits = facts["commits"] || []

    heads = for {_id, {%Answer{head: head}, _answered}} <- earlier, uniq: true, do: head

    by_head =
      Map.new(
        for head <- heads,
            index = Enum.find_index(commits, &(&1["sha"] == head)),
            index != nil do
          later = Enum.drop(commits, index + 1)
          {head, {length(later), file_paths(Enum.flat_map(later, & &1["changed_files"]))}}
        end
      )

    known =
      if by_head == %{},
        do: MapSet.new(),
        else: file_paths(facts["diff"]["files"] ++ Enum.flat_map(commits, & &1["changed_files"]))

    %{by_head: by_head, known: known}
  end

  defp file_paths(files),
    do:
      for(
        file <- files,
        path <- [file["path"], file["old_path"]],
        is_binary(path),
        into: MapSet.new(),
        do: path
      )

  defp inputs(change_request, verdict) do
    facts = facts(change_request)
    claims = if facts, do: claims(change_request)

    %{
      change_request: change_request,
      verdict: verdict,
      facts: facts,
      claims: claims || %{},
      effective: effective_policy(change_request, verdict),
      now: DateTime.utc_now()
    }
  end

  defp facts(%ChangeRequest{head: nil}), do: nil

  defp facts(change_request) do
    case ChangeRequests.get_git_facts(change_request, change_request.head) do
      {:ok, facts} -> facts.document
      {:error, :not_found} -> nil
    end
  end

  defp effective_policy(change_request, verdict) do
    project = %Project{id: change_request.project_id}

    case ReviewPolicies.get_version(project, verdict.policy_version) do
      {:ok, version} -> Document.effective(version.document)
      {:error, :not_found} -> ReviewPolicies.compiled(change_request.project_id).effective
    end
  end

  defp context_entry(reason),
    do: %{rule: reason["rule"], subject: reason["subject"], message: reason["message"]}

  defp passed(verdict) do
    scenarios =
      for {_source, set} <- verdict.scenarios || %{},
          set != nil,
          scenario <- set["scenarios"],
          scenario["result"] == "passed",
          do: scenario["priority"]

    %{
      must: Enum.count(scenarios, &(&1 == "must")),
      should: Enum.count(scenarios, &(&1 == "should")),
      workflows: for({name, "passed"} <- workflows(verdict), do: name)
    }
  end

  @doc """
  Each required workflow of `verdict` with its status at the head, by
  name: the state of its assessment in `inputs.workflow_evidence`, with
  `qualified` shown as `passed` (`failed`, `missing` or `unqualified`
  otherwise). A verdict computed before assessments were stored reads its
  `required_workflow_failed` and `required_workflow_missing` reasons, and
  counts `passed` where it counted a run. The packet's `passed.workflows`
  are the `passed` names.
  """
  @spec workflows(Verdict.t()) :: [{String.t(), String.t()}]
  def workflows(%Verdict{inputs: %{"workflow_evidence" => evidence}}) when is_map(evidence) do
    for {name, assessment} <- Enum.sort(evidence) do
      case assessment do
        %{"state" => "qualified"} -> {name, "passed"}
        %{"state" => state} -> {name, state}
        nil -> {name, "missing"}
      end
    end
  end

  def workflows(%Verdict{} = verdict) do
    subjects = fn rule ->
      for %{"rule" => ^rule, "subject" => [name]} <- verdict.reasons,
          into: MapSet.new(),
          do: name
    end

    failed = subjects.("required_workflow_failed")
    missing = subjects.("required_workflow_missing")
    required = verdict.inputs["required_workflows"] || %{}

    names =
      required |> Map.keys() |> Enum.concat(failed) |> Enum.concat(missing) |> Enum.uniq()

    for name <- Enum.sort(names) do
      status =
        cond do
          MapSet.member?(failed, name) -> "failed"
          MapSet.member?(missing, name) -> "missing"
          required[name] != nil -> "passed"
          true -> "missing"
        end

      {name, status}
    end
  end

  defp data(%{kind: "scenario_set_approval", subject: [digest]}, inputs) do
    change_request = inputs.change_request
    current = ScenarioSets.current(change_request, "intent")

    {approved, changes} =
      case ScenarioSets.compare(change_request, "intent", %{}) do
        {:ok, comparison} -> {comparison.from, comparison.changes}
        {:error, _reason} -> {nil, []}
      end

    %{
      digest: digest,
      version: current && current.version,
      approved_digest: approved && approved.digest,
      changes: changes
    }
  end

  defp data(%{kind: "diff_only_set"}, inputs) do
    set = inputs.verdict.scenarios["diff"] || %{}
    current = ScenarioSets.current(inputs.change_request, "diff")

    %{
      digest: set["digest"],
      version: set["version"],
      graded: set["graded"],
      revision: current && current.front_matter["revision"],
      scenarios: Enum.map(set["scenarios"] || [], &Map.take(&1, ~w(id priority result run_id)))
    }
  end

  defp data(%{kind: "diff_set_weakened", subject: ["diff", id]}, inputs) do
    set = inputs.verdict.scenarios["diff"] || %{}
    current = diff_version(inputs.change_request, set["version"])
    baseline = diff_version(inputs.change_request, set["baseline_version"])
    changes = if current && baseline, do: ScenarioSets.changes(baseline, current), else: []
    entry = Enum.find(changes, %{}, &(&1.id == id))

    %{
      id: id,
      change: entry[:change],
      from_priority: entry[:from_priority],
      to_priority: entry[:to_priority],
      version: set["version"],
      digest: set["digest"],
      baseline: %{
        version: set["baseline_version"],
        digest: inputs.verdict.inputs["diff_baseline_digest"]
      },
      edited_musts:
        for(
          %{id: edited, change: "changed", from_priority: "must", to_priority: "must"} <- changes,
          do: edited
        )
    }
  end

  defp data(%{kind: "failed_scenario", subject: [source, id]}, inputs) do
    {set, scenario, run} = scenario_run(inputs, source, id)
    result = run && result(run, id)

    %{
      id: id,
      priority: scenario["priority"],
      digest: set["digest"],
      run_id: run && run.run_id,
      commit: run && run.source_commit,
      failed_step: result && result["failed_step"],
      reason: result && result["reason"],
      artifacts: if(run, do: artifacts(run, result, inputs.now), else: [])
    }
  end

  defp data(%{kind: "not_run", subject: [source, id]}, inputs) do
    {set, scenario, run} = scenario_run(inputs, source, id)
    result = run && result(run, id)

    %{
      id: id,
      priority: scenario["priority"],
      digest: set["digest"],
      run_id: run && run.run_id,
      reason: result && result["reason"]
    }
  end

  defp data(%{kind: "spec_gap", subject: [capability, requirement, scenario]}, inputs) do
    row = %{"capability" => capability, "requirement" => requirement, "scenario" => scenario}
    intent = inputs.verdict.scenarios["intent"] || %{}

    %{
      capability: capability,
      requirement: requirement,
      scenario: scenario,
      digest: intent["digest"],
      version: intent["version"],
      covering_claims: covering_claims(inputs.claims, row)
    }
  end

  defp data(%{kind: "one_way_door"}, inputs) do
    %{
      door_reason: inputs.claims["door_reason"],
      reach: inputs.claims["reach"],
      decisions: decisions(inputs.claims, nil)
    }
  end

  defp data(%{kind: "unproven_claim"}, inputs) do
    minimum = inputs.effective["claims"]["min_proof_level"]
    floor = rank(minimum)

    %{
      min_proof_level: minimum,
      claims: unproven(inputs.claims, floor)
    }
  end

  defp data(%{kind: "open_item", subject: [index, _risk]}, inputs) do
    entry = Enum.at(inputs.claims["left_open"] || [], String.to_integer(index)) || %{}
    %{risk: entry["risk"], location: entry["location"], affected: entry["affected"]}
  end

  defp data(%{kind: "question", subject: [id]}, inputs) do
    question = Enum.find(inputs.claims["questions"] || [], &(&1["id"] == id)) || %{}

    %{
      id: id,
      text: question["text"],
      options: question["options"],
      recommendation: question["recommendation"]
    }
  end

  defp data(%{kind: "sensitive_path", subject: [glob | matched]}, inputs) do
    matched = MapSet.new(matched)

    files =
      for file <- diff_files(inputs),
          MapSet.member?(matched, file["path"]) or MapSet.member?(matched, file["old_path"]),
          do: %{
            path: file["path"],
            old_path: Map.get(file, "old_path"),
            additions: file["additions"],
            deletions: file["deletions"]
          }

    %{glob: glob, files: files, decisions: decisions(inputs.claims, matched)}
  end

  defp data(%{kind: "size", rule: rule}, inputs) do
    files = diff_files(inputs)
    size = inputs.effective["size"]

    %{
      limit: rule,
      changed_files: length(files),
      changed_lines: Enum.reduce(files, 0, &(&1["additions"] + &1["deletions"] + &2)),
      max_changed_files: size["max_changed_files"],
      max_changed_lines: size["max_changed_lines"]
    }
  end

  defp data(%{kind: "unmapped_area", subject: paths}, inputs) do
    %{paths: paths, feature_index_version: inputs.verdict.coverage["version"]}
  end

  defp data(%{kind: "merge_conflict_resolved", subject: [scope, _key | paths]}, inputs) do
    resolved = Map.put(resolution_data(inputs.change_request), :paths, paths)

    case scope do
      "feature:" <> id ->
        version = index_version(inputs)
        feature = version && Enum.find(version.features, &(&1["id"] == id))
        Map.merge(resolved, %{id: id, title: feature && feature["title"]})

      glob ->
        Map.put(resolved, :glob, glob)
    end
  end

  defp data(%{kind: "code_review", subject: [review_id]}, inputs),
    do: CodeReviews.item_data(inputs.change_request, review_id)

  defp data(%{kind: "undriven_feature", subject: [id]}, inputs) do
    feature =
      case index_version(inputs) do
        nil -> nil
        version -> Enum.find(version.features, &(&1["id"] == id))
      end

    paths =
      if feature do
        regexes = Enum.map(feature["paths"], &Glob.compile/1)

        ignore =
          Enum.map(
            ReviewPolicies.ignore_paths(inputs.effective) ++
              inputs.effective["coverage"]["ignore_paths"],
            &Glob.compile/1
          )

        for file <- diff_files(inputs),
            not FeatureIndex.ignored?(file, ignore),
            path <- Enum.filter([file["path"], file["old_path"]], &is_binary/1),
            Enum.any?(regexes, &Glob.match?(&1, path)),
            uniq: true,
            do: path
      else
        []
      end

    %{id: id, title: feature && feature["title"], paths: Enum.sort(paths)}
  end

  # A merged change request keeps the resolution that applied at merge on its
  # merge record; applying_resolution/1 returns nil once it merged.
  defp resolution_data(%{state: "merged", merged_resolution: %{} = resolution}),
    do: %{
      commit: resolution["commit"],
      base: resolution["base"],
      patch_id: resolution["patch_id"]
    }

  defp resolution_data(change_request) do
    case MergeLeases.applying_resolution(change_request) do
      nil -> %{commit: nil, base: nil, patch_id: nil}
      resolution -> Map.take(resolution, [:commit, :base, :patch_id])
    end
  end

  defp index_version(inputs) do
    case inputs.verdict.coverage["version"] do
      nil ->
        nil

      number ->
        case FeatureIndex.get_version(%Project{id: inputs.change_request.project_id}, number) do
          {:ok, %IndexVersion{} = version} -> version
          {:error, :not_found} -> nil
        end
    end
  end

  defp diff_version(_change_request, nil), do: nil

  defp diff_version(change_request, number) do
    case ScenarioSets.get_version(change_request, "diff", number) do
      {:ok, version} -> version
      {:error, :not_found} -> nil
    end
  end

  defp diff_files(%{facts: nil}), do: []
  defp diff_files(%{facts: facts}), do: facts["diff"]["files"]

  defp decisions(claims, paths) do
    for decision <- claims["decisions"] || [],
        paths == nil or MapSet.member?(paths, decision["path"]),
        do: %{
          id: decision["id"],
          path: decision["path"],
          hunk: decision["hunk"],
          note: decision["note"]
        }
  end

  defp covering_claims(claims, row) do
    for entry <- claims["safe_because"] || [],
        entry["covers"] == row,
        do: %{fact: entry["fact"], proof: entry["proof"], evidence: Map.get(entry, "evidence")}
  end

  defp unproven(claims, floor) do
    for entry <- claims["safe_because"] || [],
        rank(entry["proof"]) < floor,
        do: %{
          fact: entry["fact"],
          location: entry["location"],
          proof: entry["proof"],
          evidence: Map.get(entry, "evidence"),
          covers: Map.get(entry, "covers")
        }
  end

  defp rank(level), do: Enum.find_index(Document.proof_levels(), &(&1 == level))

  defp scenario_run(inputs, source, id) do
    set = inputs.verdict.scenarios[source] || %{}
    scenario = Enum.find(set["scenarios"] || [], &(&1["id"] == id)) || %{}

    run =
      case scenario["run_id"] do
        nil ->
          nil

        run_id ->
          Repo.one(
            from r in Run,
              where: r.project_id == ^inputs.change_request.project_id and r.run_id == ^run_id,
              preload: [artifacts: ^from(a in Artifact, order_by: a.artifact_id)]
          )
      end

    {set, scenario, run}
  end

  defp result(run, id),
    do: Enum.find(run.document["results"], &(SetDocument.id_string(&1["id"]) == id))

  defp artifacts(run, result, now) do
    evidence = MapSet.new((result && result["evidence"]) || [])

    for artifact <- run.artifacts,
        MapSet.member?(evidence, artifact.artifact_id),
        do: artifact(artifact, now)
  end

  defp artifact(%Artifact{expired: true} = artifact, _now),
    do: artifact_entry(artifact, nil, nil, true)

  defp artifact(%Artifact{} = artifact, now) do
    if ObjectStore.configured?() do
      url = ObjectStore.presign_get(artifact.object_key, %{expires_in: @url_ttl_seconds})
      artifact_entry(artifact, url, DateTime.add(now, @url_ttl_seconds, :second), false)
    else
      artifact_entry(artifact, nil, nil, false)
    end
  end

  defp artifact_entry(artifact, url, expires_at, expired) do
    %{
      id: artifact.artifact_id,
      content_type: artifact.content_type,
      size: artifact.size,
      url: url,
      expires_at: expires_at,
      expired: expired
    }
  end
end
