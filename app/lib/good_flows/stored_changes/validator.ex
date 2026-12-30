defmodule GoodFlows.StoredChanges.Validator do
  @moduledoc """
  The rules of goodflows 0.15.0's `goodflows change validate` (`check()` in
  `src/change_requests/changes.rs` of agoodway/goodflows), ported to run on
  a stored change's files, with `goodflows-change/2` in place of
  `goodflows-change/1` and its `status` key, and with the rules of the
  change's `type` (`feature`, `fix` or `chore`) that 0.15.0 does not have. A
  change without a `type` is a `feature`, held to 0.15.0's rules.

  `check/1` is pure. It takes the change's files (path within the change
  to text), its declared artifact paths, the project's specs snapshot
  (`goodflows/specs/<capability>/spec.md` to text, or nil when the project
  has none) and its dependencies as `GoodFlows.StoredChanges.Validation`
  resolved them, and returns every error and warning as `{path, message}`
  in 0.15.0's order. `path` is the file within the change, or nil for a
  problem that belongs to no single file. A line number stays in the
  message, as 0.15.0 writes it.

  The checks a push already refuses with `422` (paths, sizes, U+0000,
  `change.md`'s format, id and `status`, the `qa-scenarios.md` front
  matter, artifact paths and citations) are assumed to have passed;
  messages for the rules that can still fail follow 0.15.0's.

  Where 0.15.0 resolves `depends_on` against the directories under
  `goodflows/changes/`, the server resolves each id against its stored
  changes (see `t:dependency/0`); a dependency taken to be in the snapshot
  has no deltas applied. Where 0.15.0 names the active change that adds a
  missing delta target, the server names a stored change from `:active`
  (see `t:input/0`). Without a snapshot, a change that reads durable
  specs gets one error saying to upload them, and the delta-target and
  `covers` checks are skipped.
  """

  alias GoodFlows.FrontMatter
  alias GoodFlows.JsonDocument
  alias GoodFlows.StoredChanges.{Change, Files}
  alias GoodFlows.TestReports.Shape
  alias GoodFlows.WorkflowRuns.Validator, as: RunValidator

  @format "goodflows-change/2"
  @set_format "qa-scenarios/2"
  @verification "goodflows-verification/1"
  @specs "goodflows/specs"
  @keys ~w(format id size door capabilities depends_on goals non_goals anti_goals decisions
           left_to_builder)
  @optional_keys ~w(links type)
  @stamp_keys ~w(format change base deltas files open)
  @artifacts "artifacts/"
  @no_to "a RENAMED FROM: line has no TO: line; add its - TO: `### Requirement: <new name>` line"
  @no_snapshot "The project has no specs snapshot, and this change reads its durable specs " <>
                 "(a spec delta, or a covers entry naming a capability the change has no " <>
                 "delta for); upload the project's specs with PUT /api/v1/projects/:project/specs " <>
                 "and validate again"

  @typedoc """
  How a `depends_on` id resolved: `{:apply, depends_on, files}` for a stored
  change whose latest version's deltas are applied, `:in_snapshot` for one
  taken to be in the snapshot already, or why it does not resolve.
  """
  @type dependency ::
          {:apply, [String.t()], %{String.t() => String.t()}}
          | :in_snapshot
          | :abandoned
          | :no_version
          | :unknown

  @typedoc """
  The change and everything its validation reads. `active` holds the
  project's other active stored changes (not abandoned, latest version
  not archived), id to the spec deltas of their latest version, for the
  hint naming the change that adds a missing delta target. `untyped` is
  true for a version stored by a server that did not read `type`: it is
  checked as a `feature`, and a `type` in it is an error.
  """
  @type input :: %{
          optional(:active) => %{String.t() => %{String.t() => String.t()}},
          optional(:untyped) => boolean(),
          id: String.t(),
          files: %{String.t() => String.t()},
          artifacts: [String.t()],
          specs: %{String.t() => String.t()} | nil,
          dependencies: %{String.t() => dependency()}
        }

  @typedoc "An error or warning: the file within the change, or nil, and the message."
  @type problem :: {String.t() | nil, String.t()}

  @doc "Every error and warning of the change, in 0.15.0's order."
  @spec check(input()) :: %{errors: [problem()], warnings: [problem()]}
  def check(%{id: id, files: files} = input) do
    change_fm = front_matter(files["change.md"])
    scenarios_fm = front_matter(files["qa-scenarios.md"])

    graph = %{
      id: id,
      self: own_dependencies(change_fm),
      deps: input.dependencies,
      active: Map.get(input, :active, %{})
    }

    specs = input.specs

    {type, type_errors} = type(change_fm, Map.get(input, :untyped, false))
    {meta, meta_errors, meta_warnings} = read_meta(change_fm, id)
    {deltas, delta_errors} = deltas(files)
    order = order(graph)

    dependency_errors = dependency_errors(meta, graph)
    cycle_errors = cycle_errors(graph)
    capability_errors = capability_errors(meta, deltas)

    {merged, merge_errors} =
      if specs == nil,
        do: {[], no_snapshot_errors(deltas, scenarios_fm)},
        else: merge(deltas, specs, graph, order)

    {ref_errors, ref_warnings, cited} = refs(deltas, meta)

    {uncited_errors, uncited_warnings} =
      if cites?(type, deltas), do: uncited(meta, cited), else: {[], []}

    errors =
      meta_errors ++
        type_errors ++
        chore_errors(type, meta, files, deltas) ++
        delta_errors ++
        dependency_errors ++
        cycle_errors ++
        capability_errors ++
        merge_errors ++
        ref_errors ++
        uncited_errors ++
        missing_scenarios(type, files) ++
        scenarios(
          files["qa-scenarios.md"],
          scenarios_fm,
          id,
          deltas,
          merged,
          {specs, graph, order}
        ) ++
        must_errors(type, scenarios_fm) ++
        artifact_errors(input.artifacts) ++
        leftovers(files) ++
        stamp_errors(files["verification.md"], id)

    warnings = meta_warnings ++ ref_warnings ++ uncited_warnings ++ budget_warnings(meta, deltas)
    %{errors: errors, warnings: warnings}
  end

  ## change.md

  defp front_matter(nil), do: {:error, []}
  defp front_matter(""), do: {:error, []}

  defp front_matter(text) do
    case Files.split(text) do
      {nil, _body} ->
        {:error, ["must start with YAML front matter between --- lines"]}

      _split ->
        case FrontMatter.parse(text) do
          {:ok, fields} -> {:ok, fields}
          {:error, message} -> {:error, [front_matter_message(message, text)]}
        end
    end
  end

  defp front_matter_message("is not valid YAML", _text),
    do: "the front matter is not valid YAML; fix the YAML between the --- lines"

  defp front_matter_message("has a duplicate key", text) do
    case text |> Files.split() |> elem(0) |> duplicate_key() do
      nil ->
        "the front matter has a duplicate key; keep one of each repeated key"

      key ->
        "the front matter has a duplicate key, #{key}; keep one #{key} and delete the others"
    end
  end

  defp front_matter_message(message, _text), do: "the front matter " <> message

  # The first key repeated within one mapping, found the way
  # `FrontMatter.parse/1` found it: as a JSON object when the front matter
  # is one, else from yamerl's tokens, stopping at the repeat. It is only
  # named when it is short printable text.
  defp duplicate_key(yaml) do
    key =
      with :ok <- JsonDocument.check_depth(yaml, 16),
           {:ok, %Jason.OrderedObject{} = object} <- JsonDocument.decode(yaml) do
        json_duplicate(object)
      else
        _not_a_json_object -> yaml_duplicate(yaml)
      end

    if is_binary(key) and byte_size(key) in 1..64 and String.printable?(key) and
         not String.contains?(key, ["\n", "\r"]),
       do: key
  end

  defp json_duplicate(%Jason.OrderedObject{values: pairs}) do
    {_seen, found} =
      Enum.reduce_while(pairs, {MapSet.new(), nil}, fn {key, value}, {seen, nil} ->
        cond do
          MapSet.member?(seen, key) -> {:halt, {seen, key}}
          found = json_duplicate(value) -> {:halt, {seen, found}}
          true -> {:cont, {MapSet.put(seen, key), nil}}
        end
      end)

    found
  end

  defp json_duplicate(list) when is_list(list), do: Enum.find_value(list, &json_duplicate/1)
  defp json_duplicate(_value), do: nil

  defp yaml_duplicate(yaml) do
    _parser =
      :string
      |> :yamerl_parser.new([{:token_fun, key_fun([])}])
      |> :yamerl_parser.last_chunk(yaml)

    nil
  catch
    :throw, {__MODULE__, :duplicate_key, key} -> List.to_string(key)
    _kind, _reason -> nil
  end

  # The stack holds `:sequence` or `{:mapping, keys, key_next?}`.
  defp key_fun(stack), do: &{:ok, key_fun(key_token(&1, stack))}

  defp key_token(token, stack) do
    case {elem(token, 0), stack} do
      {:yamerl_collection_start, stack} ->
        frame =
          if elem(token, 5) == :mapping, do: {:mapping, MapSet.new(), false}, else: :sequence

        [frame | key_done(stack)]

      {:yamerl_collection_end, stack} ->
        Enum.drop(stack, 1)

      {:yamerl_mapping_key, [{:mapping, keys, _key_next} | rest]} ->
        [{:mapping, keys, true} | rest]

      {:yamerl_scalar, [{:mapping, keys, true} | rest]} ->
        key = elem(token, 6)

        if MapSet.member?(keys, key),
          do: throw({__MODULE__, :duplicate_key, key}),
          else: [{:mapping, MapSet.put(keys, key), false} | rest]

      {_other, stack} ->
        stack
    end
  end

  defp key_done([{:mapping, keys, true} | stack]), do: [{:mapping, keys, false} | stack]
  defp key_done(stack), do: stack

  defp own_dependencies(parsed) do
    case parsed do
      {:ok, %{"depends_on" => list}} when is_list(list) -> Enum.filter(list, &is_binary/1)
      _other -> []
    end
  end

  defp read_meta(parsed, id) do
    case parsed do
      {:ok, fields} ->
        {meta, errors, warnings} = meta(fields, id)
        {meta, at("change.md", errors), at("change.md", warnings)}

      {:error, messages} ->
        {nil, at("change.md", messages), []}
    end
  end

  defp at(path, messages), do: Enum.map(messages, &{path, &1})

  defp meta(fields, id) do
    keys = fields |> Map.keys() |> Enum.sort()

    errors =
      List.wrap(links(fields)) ++
        for(
          key <- keys,
          key not in @keys and key not in @optional_keys,
          do: "unknown field #{key}; remove it"
        ) ++
        for(key <- @keys, not Map.has_key?(fields, key), do: "#{key} is required") ++
        if(fields["format"] != @format, do: ["format must be #{@format}"], else: []) ++
        if(fields["id"] != id, do: ["id must be #{id}, the change's id"], else: [])

    {size, size_errors} = pick(fields, "size", ~w(small project))
    {door, door_errors} = pick(fields, "door", ~w(one_way two_way))
    {capabilities, capability_errors} = capabilities(fields)
    {depends_on, depends_errors} = depends_on(fields)
    {ids, id_errors} = ids(fields)
    {left_errors, left_warnings} = left_to_builder(fields)

    meta = %{size: size, door: door, capabilities: capabilities, depends_on: depends_on, ids: ids}

    {meta,
     errors ++
       size_errors ++
       door_errors ++ capability_errors ++ depends_errors ++ id_errors ++ left_errors,
     left_warnings}
  end

  defp pick(fields, key, allowed) do
    value = fields[key]

    cond do
      is_binary(value) and value in allowed -> {value, []}
      Map.has_key?(fields, key) -> {"", ["#{key} must be #{Enum.join(allowed, " or ")}"]}
      true -> {"", []}
    end
  end

  defp list(fields, key) do
    case fields[key] do
      items when is_list(items) -> {items, []}
      nil -> {[], []}
      _other -> {[], ["#{key} must be a list; write it as a YAML list such as [a, b]"]}
    end
  end

  defp capabilities(fields) do
    {items, errors} = list(fields, "capabilities")

    {capabilities, item_errors} =
      Enum.reduce(items, {[], []}, fn value, {known, errors} ->
        cond do
          not (is_binary(value) and capability_name?(value)) ->
            {known,
             errors ++
               [
                 "capabilities must be names such as change-requests or area/name " <>
                   "(a-z, 0-9 and -)"
               ]}

          value in known ->
            {known, errors ++ ["capability #{value} is listed twice; list it once"]}

          true ->
            {known ++ [value], errors}
        end
      end)

    {capabilities, errors ++ item_errors}
  end

  defp depends_on(fields) do
    {items, errors} = list(fields, "depends_on")

    Enum.reduce(items, {[], errors}, fn value, {ids, errors} ->
      if change_id?(value),
        do: {ids ++ [value], errors},
        else: {ids, errors ++ ["depends_on must list change ids"]}
    end)
  end

  defp ids(fields) do
    {ids, errors} =
      Enum.reduce(
        [{"goals", "goal"}, {"non_goals", "non_goal"}, {"anti_goals", "anti_goal"}],
        {[], []},
        fn {key, kind}, {ids, errors} ->
          {items, list_errors} = list(fields, key)

          items
          |> Enum.with_index()
          |> Enum.reduce({ids, errors ++ list_errors}, fn {item, index}, {ids, errors} ->
            label = "#{key}[#{index}]"
            object_errors = object(item, ~w(id text), [], label)
            {id, id_errors} = item_id(item, label)
            add_id(ids, errors ++ object_errors ++ id_errors, id, kind)
          end)
        end
      )

    {items, list_errors} = list(fields, "decisions")

    {ids, errors} =
      items
      |> Enum.with_index()
      |> Enum.reduce({ids, errors ++ list_errors}, fn {item, index}, {ids, errors} ->
        label = "decisions[#{index}]"
        object_errors = object(item, ~w(id question answer by why), ~w(rejected), label)

        {by, by_errors} =
          case item_field(item, "by") do
            by when by in ["user", "agent"] -> {by, []}
            _other -> {"agent", ["#{label}: by must be user or agent"]}
          end

        rejected_errors =
          if is_map(item) and Map.has_key?(item, "rejected") and not rejected?(item["rejected"]),
            do: ["#{label}: rejected must list the options not chosen"],
            else: []

        {id, id_errors} = item_id(item, label)
        add_id(ids, errors ++ object_errors ++ by_errors ++ rejected_errors ++ id_errors, id, by)
      end)

    {Map.new(ids), errors}
  end

  defp rejected?(list) when is_list(list),
    do: Enum.all?(list, &(is_binary(&1) and String.trim(&1) != ""))

  defp rejected?(_value), do: false

  defp item_field(item, key) when is_map(item), do: item[key]
  defp item_field(_item, _key), do: nil

  defp object(item, required, optional, label) when is_map(item) do
    unknown =
      for key <- item |> Map.keys() |> Enum.sort(),
          key not in required and key not in optional,
          do: "#{label}: unknown field #{key}; remove it"

    missing =
      for key <- required,
          key != "by",
          not (is_binary(item[key]) and String.trim(item[key]) != ""),
          do: "#{label}: #{key} must be a nonempty string"

    unknown ++ missing
  end

  defp object(_item, _required, _optional, label),
    do: ["#{label}: must be a mapping; write it as key: value fields"]

  defp item_id(item, label) do
    case item_field(item, "id") do
      id when is_binary(id) ->
        if byte_size(id) <= 32 and Regex.match?(~r/\A[A-Za-z0-9][A-Za-z0-9._-]*\z/, id),
          do: {id, []},
          else:
            {nil, ["#{label}: id must be up to 32 letters, digits, ., _ or -, such as G1 or D2"]}

      _other ->
        {nil, []}
    end
  end

  defp add_id(ids, errors, nil, _kind), do: {ids, errors}

  defp add_id(ids, errors, id, kind) do
    if List.keymember?(ids, id, 0),
      do:
        {List.keystore(ids, id, 0, {id, kind}),
         errors ++
           [
             "id #{id} is used twice; goal and decision ids share one namespace; " <>
               "give each goal and decision its own id"
           ]},
      else: {ids ++ [{id, kind}], errors}
  end

  defp left_to_builder(fields) do
    {items, errors} = list(fields, "left_to_builder")

    errors =
      if Enum.any?(items, &(not (is_binary(&1) and String.trim(&1) != ""))),
        do: errors ++ ["left_to_builder must list nonempty strings"],
        else: errors

    warnings =
      if items == [] and Map.has_key?(fields, "left_to_builder"),
        do: [
          "left_to_builder is empty; name what the builder decides, so silence never means " <>
            "forgotten"
        ],
        else: []

    {errors, warnings}
  end

  # The first problem with `links`, held to the rules a workflow run's
  # `links` is held to; never echoes a value written inside it, only the
  # name of an unknown field.
  defp links(%{"links" => nil}),
    do: "links has no value; list tickets or threads under it, or delete the line"

  defp links(%{"links" => links} = fields) do
    ticket_problem(links) ||
      case Shape.check(links, RunValidator.links_spec(), ["links"]) ++
             RunValidator.links_errors(fields) do
        [] -> nil
        [{path, message} | _rest] -> link_message(path, message, links)
      end
  end

  defp links(_fields), do: nil

  @thread_form "a thread is an https URL of at most 2,048 bytes with a host and a path and " <>
                 "no user, query or fragment, such as https://ampcode.com/threads/T-1"
  @ticket_form "a ticket is 1 to 64 printable ASCII characters with no space or comma, " <>
                 "such as GOO-291"

  defp link_message(["links", "threads", index], message, _links)
       when message in ["is invalid", "is too long"],
       do: "links.threads[#{index}] #{message}; #{@thread_form}"

  defp link_message(["links", "tickets", index], message, _links)
       when message in ["has invalid format", "can't be blank", "is too long"],
       do: "links.tickets[#{index}] #{message}; #{@ticket_form}"

  defp link_message(["links"], "has an unknown field", links) do
    case links |> Map.keys() |> Enum.reject(&(&1 in ["threads", "tickets"])) |> Enum.sort() do
      [field] ->
        "links has an unknown field, #{field}; remove it; links has only threads and tickets"

      fields ->
        "links has unknown fields, #{Enum.join(fields, ", ")}; remove them; " <>
          "links has only threads and tickets"
    end
  end

  defp link_message(path, message, _links), do: "#{JsonDocument.render_path(path)} #{message}"

  defp ticket_problem(%{"tickets" => tickets}) when is_list(tickets) do
    tickets
    |> Enum.with_index()
    |> Enum.find_value(fn {ticket, index} ->
      label = "links.tickets[#{index}]"

      cond do
        is_number(ticket) ->
          "#{label} is a number in YAML, but tickets are strings; quote it, such as \"291\". " <>
            "A ticket of only digits with a leading zero, such as 007, is refused quoted or not"

        is_boolean(ticket) ->
          "#{label} is true or false in YAML, but tickets are strings; quote it, such as \"True\""

        is_nil(ticket) ->
          "#{label} is null in YAML, but tickets are strings; quote it, such as \"~\", or " <>
            "delete the entry if it is empty"

        is_binary(ticket) and Regex.match?(~r/\A[+-]?0[0-9]+\z/, ticket) ->
          "#{label} is only digits with a leading zero, which goodflows_web reads as a " <>
            "number, and quoting does not help; write the ticket with its prefix, such as " <>
            "GOO-007, or leave it out"

        true ->
          nil
      end
    end)
  end

  defp ticket_problem(_links), do: nil

  defp capability_name?(name) do
    name
    |> String.split("/")
    |> Enum.all?(&Regex.match?(~r/\A[a-z0-9][a-z0-9-]*\z/, &1))
  end

  defp change_id?(value),
    do:
      is_binary(value) and byte_size(value) in 1..64 and
        Regex.match?(~r/\A[a-z0-9][a-z0-9-]*\z/, value)

  ## Type

  defp type({:ok, %{"type" => _type}}, true),
    do:
      {"feature",
       [
         {"change.md",
          "type was not read when this version was stored, so the version is a feature; " <>
            "push the change again with an edit to store its type"}
       ]}

  defp type({:ok, %{"type" => type}}, false) do
    if type in Change.types(),
      do: {type, []},
      else:
        {"feature",
         [
           {"change.md",
            "type must be feature, fix or chore#{found_type(type)}; set one of them, or " <>
              "delete the line for a feature. The change is checked as a feature until then"}
         ]}
  end

  defp type(_parsed, _untyped), do: {"feature", []}

  defp found_type(type) when is_binary(type) do
    short = if String.length(type) > 32, do: String.slice(type, 0, 32) <> "…", else: type
    ", not #{inspect(short)}"
  end

  defp found_type(_type), do: ""

  defp chore_errors("chore", meta, files, deltas) do
    delta_errors =
      for delta <- deltas,
          do:
            {delta.file,
             "a chore changes no behavior, so it has no spec delta; delete this file, or set " <>
               "type to feature or fix in change.md"}

    scenarios_errors =
      if Map.has_key?(files, "qa-scenarios.md"),
        do: [
          {"qa-scenarios.md",
           "a chore changes no behavior, so it has no scenarios; delete this file, or set " <>
             "type to feature or fix in change.md"}
        ],
        else: []

    door_errors =
      if meta.door == "one_way",
        do: [
          {"change.md",
           "a chore's door must be two_way; set door to two_way, or set type to feature or " <>
             "fix when the work cannot be undone"}
        ],
        else: []

    door_errors ++ delta_errors ++ scenarios_errors
  end

  defp chore_errors(_type, _meta, _files, _deltas), do: []

  # Whether the type's goals and decisions need a requirement citing them.
  defp cites?("chore", _deltas), do: false
  defp cites?("fix", deltas), do: deltas != []
  defp cites?("feature", _deltas), do: true

  defp missing_scenarios(_type, %{"qa-scenarios.md" => _text}), do: []
  defp missing_scenarios("chore", _files), do: []

  defp missing_scenarios("fix", _files),
    do: [
      {"qa-scenarios.md",
       "missing; a fix needs a Must scenario that proves the bug is gone; add " <>
         "qa-scenarios.md with format qa-scenarios/2 and source intent"}
    ]

  defp missing_scenarios("feature", _files),
    do: [
      {"qa-scenarios.md",
       "missing; a feature needs an intent scenario set; add qa-scenarios.md with " <>
         "format qa-scenarios/2 and source intent"}
    ]

  defp must_errors("fix", {:ok, fields}) do
    scenarios = if is_list(fields["scenarios"]), do: fields["scenarios"], else: []

    if Enum.any?(scenarios, &match?(%{"priority" => "must"}, &1)),
      do: [],
      else: [
        {"qa-scenarios.md",
         "has no Must scenario; a fix needs one that proves the bug is gone; add it, or set " <>
           "an existing scenario's priority to must"}
      ]
  end

  defp must_errors(_type, _parsed), do: []

  ## Dependencies

  defp dependencies(%{id: id, self: self}, id), do: self

  defp dependencies(%{deps: deps}, other) do
    case deps[other] do
      {:apply, depends_on, _files} -> depends_on
      _other -> []
    end
  end

  defp active?(%{id: id}, id), do: true
  defp active?(%{deps: deps}, other), do: match?({:apply, _deps, _files}, deps[other])

  # The applied dependencies of the change, each after its own, otherwise in id order.
  defp order(graph) do
    {out, _seen} = visit(graph, graph.id, MapSet.new([graph.id]), [])
    Enum.reverse(out)
  end

  defp visit(graph, id, seen, out) do
    graph
    |> dependencies(id)
    |> Enum.sort()
    |> Enum.reduce({out, seen}, fn dep, {out, seen} ->
      if active?(graph, dep) and not MapSet.member?(seen, dep) do
        {out, seen} = visit(graph, dep, MapSet.put(seen, dep), out)
        {[dep | out], seen}
      else
        {out, seen}
      end
    end)
  end

  defp cycle_errors(graph) do
    case walk(graph, graph.id, [graph.id], %{}) do
      {:found, path} ->
        [
          {"change.md",
           "depends_on makes a cycle: " <>
             Enum.join(path, " → ") <>
             "; remove one of these ids from depends_on to break it"}
        ]

      {:none, _seen} ->
        []
    end
  end

  defp walk(graph, target, path, seen) do
    graph
    |> dependencies(List.last(path))
    |> Enum.sort()
    |> Enum.reduce_while({:none, seen}, fn dep, {:none, seen} ->
      walk_step(graph, target, path, seen, dep)
    end)
  end

  defp walk_step(_graph, target, path, _seen, target), do: {:halt, {:found, path ++ [target]}}

  defp walk_step(graph, target, path, seen, dep) do
    if active?(graph, dep) and not Map.has_key?(seen, dep) do
      case walk(graph, target, path ++ [dep], Map.put(seen, dep, true)) do
        {:found, found} -> {:halt, {:found, found}}
        {:none, seen} -> {:cont, {:none, seen}}
      end
    else
      {:cont, {:none, seen}}
    end
  end

  # Every id the change depends on, directly or through an applied
  # dependency, that does not resolve.
  defp dependency_errors(nil, _graph), do: []

  defp dependency_errors(meta, graph) do
    {errors, _seen} =
      reach(graph, Enum.map(meta.depends_on, &{&1, nil}), MapSet.new([graph.id]), [])

    at("change.md", errors |> Enum.reverse() |> Enum.uniq())
  end

  defp reach(_graph, [], seen, errors), do: {errors, seen}

  defp reach(graph, [{dep, via} | rest], seen, errors) do
    if MapSet.member?(seen, dep) do
      reach(graph, rest, seen, errors)
    else
      seen = MapSet.put(seen, dep)

      case graph.deps[dep] do
        {:apply, depends_on, _files} ->
          reach(graph, rest ++ Enum.map(depends_on, &{&1, dep}), seen, errors)

        :in_snapshot ->
          reach(graph, rest, seen, errors)

        problem ->
          reach(graph, rest, seen, [dependency_error(dep, via, problem) | errors])
      end
    end
  end

  defp dependency_error(dep, via, problem) do
    names =
      if via, do: "depends_on reaches #{dep} through #{via}", else: "depends_on names #{dep}"

    case problem do
      :abandoned ->
        "#{names}, which is abandoned; move it back to backlog or drop it from depends_on"

      :no_version ->
        "#{names}, which has no version yet; push its files first or drop it from depends_on"

      _unknown ->
        "#{names}, which is neither a stored change of this project nor in the archived list " <>
          "of the project's specs snapshot; create and push it, upload the specs with it " <>
          "archived, or drop it from depends_on"
    end
  end

  defp capability_errors(nil, _deltas), do: []

  defp capability_errors(meta, deltas) do
    found = MapSet.new(deltas, & &1.capability)

    missing =
      for capability <- meta.capabilities,
          not MapSet.member?(found, capability),
          do:
            {"change.md",
             "capability #{capability} has no delta at specs/#{capability}/spec.md; " <>
               "add that delta or drop #{capability} from capabilities"}

    unlisted =
      for delta <- deltas,
          delta.capability not in meta.capabilities,
          do:
            {delta.file,
             "capability #{delta.capability} is not listed in change.md's capabilities; " <>
               "add #{delta.capability} to capabilities or delete this delta"}

    missing ++ unlisted
  end

  ## Deltas

  @doc """
  The requirements a change's spec deltas (`specs/<capability>/spec.md`
  of `files`) list under `## ADDED Requirements` or `## MODIFIED
  Requirements`: capability to requirement name to the names of the
  requirement's `#### Scenario:` headings, parsed as `check/1` parses
  them. A delta with errors still gives the requirements it holds.
  """
  @spec delta_requirements(%{String.t() => String.t()}) ::
          %{String.t() => %{String.t() => [String.t()]}}
  def delta_requirements(files) do
    {deltas, _errors} = deltas(files)

    Map.new(deltas, fn delta ->
      {delta.capability,
       for(
         r <- delta.requirements,
         r.op in [:added, :modified],
         into: %{},
         do: {r.name, r.scenarios}
       )}
    end)
  end

  defp deltas(files) do
    files
    |> Map.keys()
    |> Enum.filter(&String.starts_with?(&1, "specs/"))
    |> Enum.sort_by(&String.split(&1, "/"))
    |> Enum.map_reduce([], fn path, errors ->
      capability =
        path |> String.replace_prefix("specs/", "") |> String.replace_suffix("/spec.md", "")

      {delta, delta_errors} = parse_delta(files[path], capability, path)
      {delta, errors ++ delta_errors}
    end)
  end

  # The file's lines without their endings, with byte offsets and whether
  # each is part of a fenced code block.
  defp lines(text) do
    {out, _offset, _fence} =
      text
      |> raw_lines()
      |> Enum.reduce({[], 0, nil}, fn raw, {out, offset, fence} ->
        line = trim_newlines(raw)
        trimmed = String.trim_leading(line)
        marker = Enum.find(["```", "~~~"], &String.starts_with?(trimmed, &1))
        code = fence != nil or marker != nil

        fence =
          case {fence, marker} do
            {open, open} when open != nil -> nil
            {nil, marker} when marker != nil -> marker
            _other -> fence
          end

        {[{offset, line, code} | out], offset + byte_size(raw), fence}
      end)

    Enum.reverse(out)
  end

  # The text's lines with their line endings, as Rust's split_inclusive('\n').
  defp raw_lines(""), do: []

  defp raw_lines(text) do
    parts = :binary.split(text, "\n", [:global])
    {init, [last]} = Enum.split(parts, -1)
    Enum.map(init, &(&1 <> "\n")) ++ if(last == "", do: [], else: [last])
  end

  defp trim_newlines(raw), do: trim_end(raw, byte_size(raw))

  defp trim_end(raw, 0), do: binary_part(raw, 0, 0)

  defp trim_end(raw, n) do
    case :binary.at(raw, n - 1) do
      c when c in [?\r, ?\n] -> trim_end(raw, n - 1)
      _other -> binary_part(raw, 0, n)
    end
  end

  defp heading(line) do
    level = hashes(line, 0)
    rest = binary_part(line, level, byte_size(line) - level)

    if level in 1..6 and String.starts_with?(rest, " "), do: {level, String.trim(rest)}
  end

  defp hashes(<<"#", rest::binary>>, count), do: hashes(rest, count + 1)
  defp hashes(_line, count), do: count

  defp requirement_name("Requirement:" <> name) do
    case String.trim(name) do
      "" -> nil
      name -> name
    end
  end

  defp requirement_name(_title), do: nil

  @sections %{
    "ADDED Requirements" => :added,
    "MODIFIED Requirements" => :modified,
    "REMOVED Requirements" => :removed,
    "RENAMED Requirements" => :renamed
  }

  defp parse_delta(text, capability, file) do
    state = %{op: nil, open: nil, from: nil, requirements: [], renames: [], errors: []}

    state =
      text
      |> lines()
      |> Enum.reduce(state, &delta_step(&2, &1, text, file))
      |> close(text, byte_size(text))

    errors =
      state.errors ++
        if(state.from, do: [@no_to], else: []) ++
        if(state.requirements == [] and state.renames == [],
          do: [
            "the delta changes no requirement; add an ADDED, MODIFIED, REMOVED or RENAMED " <>
              "requirement, or delete the file"
          ],
          else: []
        )

    delta = %{
      capability: capability,
      file: file,
      requirements: Enum.reverse(state.requirements),
      renames: Enum.reverse(state.renames)
    }

    {delta, at(file, errors)}
  end

  defp delta_step(state, {offset, line, code}, text, file) do
    case if(code, do: nil, else: heading(line)) do
      {level, title} when level <= 3 ->
        state |> close(text, offset) |> delta_heading(level, title, offset, file)

      _other ->
        delta_line(state, line, code, file)
    end
  end

  defp close(%{open: nil} = state, _text, _end), do: state

  defp close(%{open: {requirement, start, _seen}} = state, text, finish) do
    requirement = %{requirement | text: binary_part(text, start, finish - start)}
    %{state | open: nil, requirements: [requirement | state.requirements]}
  end

  defp delta_heading(state, 2, title, _offset, _file) do
    case Map.fetch(@sections, title) do
      {:ok, op} ->
        %{state | op: op}

      :error ->
        error(
          %{state | op: nil},
          "unknown section \"## #{title}\"; a delta has ADDED, MODIFIED, REMOVED and RENAMED " <>
            "Requirements sections; rename it to one of those or delete it"
        )
    end
  end

  defp delta_heading(state, 3, title, offset, _file) do
    case {state.op, requirement_name(title)} do
      {:renamed, _name} ->
        error(
          state,
          "RENAMED Requirements lists - FROM: and - TO: lines, not ### headings; " <>
            "write the rename as a - FROM: line and a - TO: line"
        )

      {nil, _name} ->
        error(
          state,
          "\"### #{title}\" is outside an ADDED, MODIFIED or REMOVED Requirements section; " <>
            "move it under one of those sections"
        )

      {_op, nil} ->
        error(state, "\"### #{title}\" must be \"### Requirement: <name>\"")

      {op, name} ->
        requirement = %{op: op, name: name, refs: nil, scenarios: [], text: ""}
        %{state | open: {requirement, offset, false}}
    end
  end

  defp delta_heading(state, _level, _title, _offset, _file), do: state

  defp error(state, message), do: %{state | errors: state.errors ++ [message]}

  defp delta_line(%{open: {requirement, start, seen}} = state, line, code, _file) do
    {requirement, seen} =
      if not code and not seen and String.trim(line) != "" do
        case String.trim(line) do
          "Refs:" <> refs ->
            ids =
              refs |> String.split(",") |> Enum.map(&String.trim/1) |> Enum.reject(&(&1 == ""))

            {%{requirement | refs: ids}, true}

          _other ->
            {requirement, true}
        end
      else
        {requirement, seen}
      end

    requirement =
      case if(code, do: nil, else: heading(line)) do
        {4, "Scenario:" <> name} ->
          %{requirement | scenarios: requirement.scenarios ++ [String.trim(name)]}

        _other ->
          requirement
      end

    %{state | open: {requirement, start, seen}}
  end

  defp delta_line(%{op: :renamed} = state, line, false, _file) do
    item =
      line
      |> String.trim()
      |> String.trim_leading("-")
      |> String.trim_leading("*")
      |> trim_items()

    cond do
      String.starts_with?(item, "FROM:") ->
        state =
          if state.from, do: error(state, @no_to), else: state

        from = renamed_name(String.replace_prefix(item, "FROM:", ""))
        state = %{state | from: from}

        if from,
          do: state,
          else: error(state, "RENAMED lines read - FROM: `### Requirement: <old name>`")

      String.starts_with?(item, "TO:") ->
        case {state.from, renamed_name(String.replace_prefix(item, "TO:", ""))} do
          {old, new} when old != nil and new != nil ->
            %{state | from: nil, renames: [{old, new} | state.renames]}

          _other ->
            error(
              %{state | from: nil},
              "each RENAMED - TO: `### Requirement: <new name>` line follows its - FROM: line"
            )
        end

      true ->
        state
    end
  end

  defp delta_line(state, _line, _code, _file), do: state

  # Rust's trim_start_matches(['-', '*']) then trim.
  defp trim_items(item), do: item |> String.replace(~r/\A[-*]+/, "") |> String.trim()

  defp renamed_name(rest) do
    rest
    |> String.trim()
    |> String.trim("`")
    |> String.trim()
    |> String.replace(~r/\A(###)+/, "")
    |> String.trim()
    |> requirement_name()
  end

  ## Specs

  defp new_spec(capability),
    do: %{head: "# #{capability} Specification\n\n## Requirements\n", blocks: [], tail: ""}

  defp parse_spec(text) do
    lines = lines(text)

    case Enum.find_index(lines, fn {_o, line, code} ->
           not code and heading(line) == {2, "Requirements"}
         end) do
      nil ->
        nil

      start ->
        {cuts, tail} =
          lines
          |> Enum.drop(start + 1)
          |> Enum.reduce_while({[], byte_size(text)}, &spec_cut/2)

        cuts = Enum.reverse(cuts)
        head_end = if cuts == [], do: tail, else: cuts |> hd() |> elem(0)
        ends = Enum.map(Enum.drop(cuts, 1), &elem(&1, 0)) ++ [tail]

        blocks =
          Enum.zip_with(cuts, ends, fn {offset, name}, finish ->
            {name, binary_part(text, offset, finish - offset)}
          end)

        %{
          head: binary_part(text, 0, head_end),
          blocks: blocks,
          tail: binary_part(text, tail, byte_size(text) - tail)
        }
    end
  end

  # Collects each requirement heading's offset and name up to the next
  # heading of level 2 or above, whose offset ends the requirements.
  defp spec_cut({offset, line, code}, {cuts, tail}) do
    case if(code, do: nil, else: heading(line)) do
      {level, _title} when level <= 2 -> {:halt, {cuts, offset}}
      {3, title} -> {:cont, {[{offset, requirement_name(title)} | cuts], tail}}
      _other -> {:cont, {cuts, tail}}
    end
  end

  defp find(spec, name), do: Enum.find_index(spec.blocks, fn {n, _text} -> n == name end)

  # The spec with `delta` applied (RENAMED, REMOVED, MODIFIED, ADDED), or
  # every target that is missing or already taken.
  defp merge_delta(spec, delta, shown, adder \\ fn _name -> nil end) do
    of = fn op -> Enum.filter(delta.requirements, &(&1.op == op)) end

    {spec, problems} =
      {spec, []}
      |> apply_each(delta.renames, &rename(&1, &2, shown, adder))
      |> apply_each(of.(:removed), &remove(&1, &2, shown, adder))
      |> apply_each(of.(:modified), &modify(&1, &2, shown, adder))
      |> apply_each(of.(:added), &add(&1, &2, shown))

    if problems == [], do: {:ok, spec}, else: {:error, at(delta.file, problems)}
  end

  # Applies `fun` to each item in order: it returns the spec, or a problem
  # that leaves the spec as it was.
  defp apply_each(acc, items, fun) do
    Enum.reduce(items, acc, fn item, {spec, problems} ->
      case fun.(spec, item) do
        {:ok, spec} -> {spec, problems}
        {:error, problem} -> {spec, problems ++ [problem]}
      end
    end)
  end

  # 0.15.0's message, with its hint when `adder` names the active change
  # that adds the requirement, and otherwise a next step.
  defp missing(op, name, shown, adder) do
    next =
      case adder.(name) do
        nil when op == "MODIFIED" ->
          "fix the name to match a requirement there, or list it under ADDED if it is new"

        nil ->
          "fix the name to match a requirement there"

        change ->
          "active change #{change} adds this requirement; add #{change} to depends_on"
      end

    {:error, "#{op} requirement \"#{name}\" is not in #{shown}; #{next}"}
  end

  defp rename(spec, {from, to}, shown, adder) do
    case {find(spec, from), find(spec, to)} do
      {nil, _to} ->
        missing("RENAMED", from, shown, adder)

      {_index, taken} when taken != nil ->
        {:error,
         ~s(RENAMED requirement "#{from}" to "#{to}", which #{shown} already has; ) <>
           "choose a TO: name it does not have"}

      {index, nil} ->
        {_name, text} = Enum.at(spec.blocks, index)

        rest =
          case :binary.match(text, "\n") do
            {n, _} -> binary_part(text, n, byte_size(text) - n)
            :nomatch -> "\n"
          end

        block = {to, "### Requirement: #{to}#{rest}"}
        {:ok, %{spec | blocks: List.replace_at(spec.blocks, index, block)}}
    end
  end

  defp remove(spec, requirement, shown, adder) do
    case find(spec, requirement.name) do
      nil -> missing("REMOVED", requirement.name, shown, adder)
      index -> {:ok, %{spec | blocks: List.delete_at(spec.blocks, index)}}
    end
  end

  defp modify(spec, requirement, shown, adder) do
    case find(spec, requirement.name) do
      nil ->
        missing("MODIFIED", requirement.name, shown, adder)

      index ->
        block = {requirement.name, merged_text(requirement)}
        {:ok, %{spec | blocks: List.replace_at(spec.blocks, index, block)}}
    end
  end

  defp add(spec, requirement, shown) do
    if find(spec, requirement.name) == nil do
      {:ok, %{spec | blocks: spec.blocks ++ [{requirement.name, merged_text(requirement)}]}}
    else
      {:error,
       "ADDED requirement \"#{requirement.name}\" is already in #{shown} (or added twice); " <>
         "use MODIFIED"}
    end
  end

  defp spec_scenarios(spec, name) do
    case find(spec, name) do
      nil ->
        []

      index ->
        {_name, text} = Enum.at(spec.blocks, index)

        for {_offset, line, false} <- lines(text),
            {4, "Scenario:" <> scenario} <- [heading(line)],
            do: String.trim(scenario)
    end
  end

  defp merged_text(requirement) do
    {out, _dropped} =
      requirement.text
      |> lines()
      |> Enum.reduce({[], false}, fn {_offset, line, code}, {out, dropped} ->
        if not dropped and not code and String.starts_with?(String.trim(line), "Refs:"),
          do: {out, true},
          else: {[line | out], dropped}
      end)

    (out |> Enum.reverse() |> Enum.map_join(&(&1 <> "\n")) |> String.trim_trailing()) <> "\n"
  end

  # The snapshot's spec of `capability` with the deltas of the applied
  # dependencies in `order` applied; a dependency delta that does not
  # apply is skipped.
  defp base_spec(specs, graph, order, capability) do
    shown = "#{@specs}/#{capability}/spec.md"

    base =
      case Map.fetch(specs, shown) do
        {:ok, text} -> snapshot_spec(text, shown)
        :error -> {:ok, new_spec(capability)}
      end

    with {:ok, spec} <- base do
      {:ok, Enum.reduce(order, spec, &apply_dependency(&2, graph.deps[&1], capability, shown))}
    end
  end

  defp snapshot_spec(text, shown) do
    case parse_spec(text) do
      nil ->
        {:error,
         "#{shown}: has no \"## Requirements\" heading; add that heading to the spec " <>
           "and upload the project's specs again"}

      spec ->
        {:ok, spec}
    end
  end

  # A dependency delta that does not apply is skipped.
  defp apply_dependency(spec, {:apply, _deps, files}, capability, shown) do
    {deltas, _errors} = deltas(files)

    deltas
    |> Enum.filter(&(&1.capability == capability))
    |> Enum.reduce(spec, fn delta, spec ->
      case merge_delta(spec, delta, shown) do
        {:ok, merged} -> merged
        {:error, _problems} -> spec
      end
    end)
  end

  # The first active change by id, other than this one and the applied
  # dependencies in `order`, whose delta of `capability` adds `name` or
  # renames a requirement to it.
  defp adder(graph, order, capability, name) do
    graph.active
    |> Enum.reject(fn {id, _files} -> id == graph.id or id in order end)
    |> Enum.sort()
    |> Enum.find_value(fn {id, files} ->
      {deltas, _errors} = deltas(files)

      if Enum.any?(deltas, &(&1.capability == capability and adds?(&1, name))), do: id
    end)
  end

  defp adds?(delta, name) do
    Enum.any?(delta.requirements, &(&1.op == :added and &1.name == name)) or
      Enum.any?(delta.renames, fn {_from, to} -> to == name end)
  end

  defp merge(deltas, specs, graph, order) do
    Enum.reduce(deltas, {[], []}, fn delta, {merged, errors} ->
      shown = "#{@specs}/#{delta.capability}/spec.md"

      adder = &adder(graph, order, delta.capability, &1)

      with {:ok, spec} <- base_spec(specs, graph, order, delta.capability),
           {:ok, spec} <- merge_delta(spec, delta, shown, adder) do
        {merged ++ [{delta.capability, spec}], errors}
      else
        {:error, problem} when is_binary(problem) -> {merged, errors ++ [{nil, problem}]}
        {:error, problems} -> {merged, errors ++ problems}
      end
    end)
  end

  defp no_snapshot_errors(deltas, scenarios_fm) do
    delta_capabilities = MapSet.new(deltas, & &1.capability)

    other_cover? =
      scenarios_fm
      |> covers()
      |> Enum.any?(fn cover ->
        is_binary(cover["capability"]) and is_binary(cover["requirement"]) and
          not MapSet.member?(delta_capabilities, cover["capability"])
      end)

    if deltas != [] or other_cover?, do: [{nil, @no_snapshot}], else: []
  end

  defp covers(parsed) do
    case parsed do
      {:ok, %{"scenarios" => scenarios}} when is_list(scenarios) ->
        for %{"covers" => covers} <- scenarios,
            is_list(covers),
            cover <- covers,
            is_map(cover),
            do: cover

      _other ->
        []
    end
  end

  ## Refs and decisions

  defp refs(deltas, meta) do
    Enum.reduce(deltas, {[], [], MapSet.new()}, fn delta, acc ->
      Enum.reduce(delta.requirements, acc, &requirement_refs(&1, &2, delta.file, meta))
    end)
  end

  defp requirement_refs(requirement, {errors, warnings, cited}, file, meta) do
    label = "requirement \"#{requirement.name}\""
    {new_errors, cited} = ref_errors(requirement.refs, label, meta, cited)
    count = length(requirement.scenarios)

    new_warnings =
      if count > 3,
        do: [
          "#{label} has #{count} scenarios; keep spec scenarios to the boundaries and put " <>
            "the rest in qa-scenarios.md"
        ],
        else: []

    {errors ++ at(file, new_errors), warnings ++ at(file, new_warnings), cited}
  end

  defp ref_errors(nil, label, _meta, cited),
    do:
      {[
         "#{label} has no Refs: line naming the goals or decisions it comes from; " <>
           "add a Refs: line under its heading, such as Refs: G1, D2"
       ], cited}

  defp ref_errors(refs, label, meta, cited) do
    unknown =
      for r <- refs,
          meta != nil and not Map.has_key?(meta.ids, r),
          do: "#{label} cites unknown id #{r}; define #{r} in change.md or fix the Refs: line"

    {unknown, Enum.reduce(refs, cited, &MapSet.put(&2, &1))}
  end

  defp uncited(nil, _cited), do: {[], []}

  defp uncited(meta, cited) do
    {errors, warnings} =
      meta.ids
      |> Enum.sort()
      |> Enum.reject(fn {id, _kind} -> MapSet.member?(cited, id) end)
      |> Enum.reduce({[], []}, fn {id, kind}, {errors, warnings} ->
        case kind do
          "user" ->
            {errors ++
               [
                 "decision #{id} was made by the user, but no requirement cites it; " <>
                   "cite #{id} on a requirement's Refs: line, or remove the decision"
               ], warnings}

          "agent" ->
            {errors,
             warnings ++
               [
                 "decision #{id} is cited by no requirement; it may decide something the " <>
                   "builder could; cite #{id} on a requirement's Refs: line, or remove the " <>
                   "decision"
               ]}

          "goal" ->
            {errors,
             warnings ++
               ["goal #{id} is cited by no requirement; cite #{id} on a requirement's Refs: line"]}

          _other ->
            {errors, warnings}
        end
      end)

    {at("change.md", errors), at("change.md", warnings)}
  end

  defp budget_warnings(nil, _deltas), do: []

  defp budget_warnings(meta, deltas) do
    count = deltas |> Enum.map(&length(&1.requirements)) |> Enum.sum()
    budget = if meta.size == "small", do: 8, else: 20

    if count > budget,
      do: [
        {nil,
         "#{count} requirements is more than #{budget} for a #{meta.size} change; check " <>
           "for over-specification or split the change"}
      ],
      else: []
  end

  ## qa-scenarios.md

  @file_scenarios "qa-scenarios.md"

  defp scenarios(nil, _parsed, _id, _deltas, _merged, _context), do: []

  defp scenarios(text, parsed, id, deltas, merged, context) do
    set_errors =
      case scenario_set(text, parsed) do
        {:ok, %{source: source, ids: ids}} ->
          if(source != "intent", do: ["source must be intent"], else: []) ++ sections(text, ids)

        {:error, problems} ->
          problems
      end

    case parsed do
      {:ok, fields} -> covered_errors(fields, set_errors, id, deltas, merged, context)
      {:error, _problems} -> at(@file_scenarios, set_errors)
    end
  end

  defp covered_errors(fields, set_errors, id, deltas, merged, context) do
    change_errors =
      if fields["change"] != id,
        do: ["change must be #{id}, the id the change request links"],
        else: []

    {cover_errors, covered} = cover_errors(fields, deltas, merged, context)

    uncovered =
      for delta <- deltas,
          requirement <- delta.requirements,
          requirement.op != :removed,
          not MapSet.member?(covered, {delta.capability, requirement.name}),
          do:
            {delta.file,
             "requirement \"#{requirement.name}\" is covered by no Must scenario in " <>
               "qa-scenarios.md; add a Must scenario that covers it"}

    at(@file_scenarios, set_errors ++ change_errors ++ cover_errors) ++ uncovered
  end

  @no_front_matter "a scenario set must start with YAML front matter between --- lines"

  defp scenario_set("", {:error, _problems}), do: {:error, [@no_front_matter]}
  defp scenario_set(_text, {:error, ["must start" <> _rest]}), do: {:error, [@no_front_matter]}
  defp scenario_set(_text, {:error, problems}), do: {:error, problems}

  defp scenario_set(_text, {:ok, fields}) do
    source = fields["source"]
    scenarios = if is_list(fields["scenarios"]), do: fields["scenarios"], else: []

    problems =
      if(fields["format"] != @set_format, do: ["format must be #{@set_format}"], else: []) ++
        if(source in ["intent", "diff"], do: [], else: ["source must be intent or diff"]) ++
        if(scenarios == [], do: ["scenarios must list at least one scenario"], else: [])

    {ids, problems} =
      scenarios
      |> Enum.with_index()
      |> Enum.reduce({[], problems}, &scenario_set_id/2)

    if problems == [], do: {:ok, %{source: source, ids: ids}}, else: {:error, problems}
  end

  defp scenario_set_id({scenario, index}, {ids, problems}) do
    case scenario_id(scenario) do
      nil ->
        {ids,
         problems ++
           [
             "scenarios[#{index}]: every scenario needs an id, a positive integer or a " <>
               "nonempty string"
           ]}

      id ->
        if id in ids,
          do:
            {ids, problems ++ ["scenario id #{id} appears twice; give each scenario its own id"]},
          else: {ids ++ [id], problems}
    end
  end

  defp scenario_id(%{"id" => id}) when is_integer(id) and id > 0, do: Integer.to_string(id)
  defp scenario_id(%{"id" => id}) when is_binary(id) and id != "", do: id
  defp scenario_id(_scenario), do: nil

  # 0.15.0's markdown::sections, for its problems only.
  defp sections(text, ids) do
    body =
      case Files.split(text) do
        {nil, _body} -> text
        {_front, body} -> body
      end

    {headings, _fence} = body |> raw_lines() |> Enum.reduce({[], nil}, &section_heading/2)
    headings = Enum.reverse(headings)

    case Enum.find_index(headings, &(&1 == {2, "Scenarios"})) do
      nil -> ["the body has no \"## Scenarios\" heading; add one above the scenario headings"]
      first -> section_errors(headings, first, ids)
    end
  end

  # Collects the ATX headings outside fenced code blocks, newest first.
  defp section_heading(raw, {headings, fence}) do
    trimmed = raw |> trim_newlines() |> String.trim_leading()
    marker = Enum.find(["```", "~~~"], &String.starts_with?(trimmed, &1))

    case {fence, marker} do
      {open, open} when open != nil -> {headings, nil}
      {nil, marker} when marker != nil -> {headings, marker}
      {nil, nil} -> {heading_of(raw) ++ headings, nil}
      _code -> {headings, fence}
    end
  end

  defp heading_of(raw) do
    level = hashes(raw, 0)
    rest = binary_part(raw, level, byte_size(raw) - level)

    if level in 1..6 and String.starts_with?(rest, " "),
      do: [{level, rest |> trim_newlines() |> String.trim()}],
      else: []
  end

  defp section_errors(headings, first, ids) do
    found =
      headings
      |> Enum.drop(first + 1)
      |> Enum.take_while(fn {level, _title} -> level > 2 end)
      |> Enum.filter(fn {level, _title} -> level in 3..4 end)
      |> Enum.flat_map(fn {_level, title} -> section_id(title, ids) end)

    counts = Enum.frequencies(found)

    twice =
      for id <- Enum.uniq(found),
          counts[id] > 1,
          do: "scenario #{id} has more than one heading; keep one heading per scenario"

    missing =
      for id <- ids,
          not Map.has_key?(counts, id),
          do: "scenario #{id} has no \"### #{id}. <name>\" heading under ## Scenarios; add one"

    twice ++ missing
  end

  defp section_id(title, ids) do
    case String.split(title, ". ", parts: 2) do
      [id, _name] -> if id in ids, do: [id], else: []
      _other -> []
    end
  end

  defp cover_errors(fields, deltas, merged, context) do
    scenarios = if is_list(fields["scenarios"]), do: fields["scenarios"], else: []

    {errors, covered, _cache} =
      scenarios
      |> Enum.with_index()
      |> Enum.reduce({[], MapSet.new(), %{}}, fn {scenario, index}, acc ->
        covers =
          if is_map(scenario) and is_list(scenario["covers"]), do: scenario["covers"], else: []

        scenario = %{
          label: "scenarios[#{index}]",
          must?: is_map(scenario) and scenario["priority"] == "must"
        }

        Enum.reduce(covers, acc, &cover(&1, &2, scenario, {deltas, merged, context}))
      end)

    {errors, covered}
  end

  defp cover(cover, {errors, covered, cache}, scenario, sources) do
    capability = item_field(cover, "capability")
    requirement = item_field(cover, "requirement")

    if is_binary(capability) and is_binary(requirement) do
      cover_requirement(
        cover,
        {capability, requirement},
        {errors, covered, cache},
        scenario,
        sources
      )
    else
      {errors ++ ["#{scenario.label}: each covers entry names a capability and a requirement"],
       covered, cache}
    end
  end

  defp cover_requirement(cover, target, {errors, covered, cache}, scenario, sources) do
    {capability, requirement} = target
    {deltas, merged, {specs, _graph, _order} = context} = sources
    {spec, cache} = cover_spec(capability, merged, cache, context)

    if specs != nil and (spec == nil or find(spec, requirement) == nil) do
      message =
        ~s(#{scenario.label}: covers #{capability}: "#{requirement}", which neither this ) <>
          "change nor #{@specs} has; fix the covers entry to name an existing requirement"

      {errors ++ [message], covered, cache}
    else
      names = fn -> cover_names(deltas, capability, requirement, specs, spec) end
      new_errors = cover_scenario_errors(cover, scenario.label, requirement, names)
      covered = if scenario.must?, do: MapSet.put(covered, target), else: covered
      {errors ++ new_errors, covered, cache}
    end
  end

  # The scenario names a covers entry may name: the delta requirement's, or
  # the spec requirement's (any name passes without a snapshot).
  defp cover_names(deltas, capability, requirement, specs, spec) do
    delta = Enum.find(deltas, &(&1.capability == capability))
    delta_requirement = delta && Enum.find(delta.requirements, &(&1.name == requirement))

    cond do
      delta_requirement -> {:names, delta_requirement.scenarios}
      specs == nil -> :any
      true -> {:names, spec_scenarios(spec, requirement)}
    end
  end

  defp cover_scenario_errors(%{"scenario" => name}, label, requirement, names)
       when is_binary(name) do
    case names.() do
      :any ->
        []

      {:names, names} ->
        if name in names,
          do: [],
          else: [
            ~s(#{label}: covers scenario "#{name}", which requirement "#{requirement}" ) <>
              "does not have; use implied: true"
          ]
    end
  end

  defp cover_scenario_errors(%{"implied" => true}, _label, _requirement, _names), do: []

  defp cover_scenario_errors(_cover, label, _requirement, _names),
    do: ["#{label}: each covers entry has a scenario name or implied: true"]

  defp cover_spec(_capability, _merged, cache, {nil, _graph, _order}), do: {nil, cache}

  defp cover_spec(capability, merged, cache, context) do
    case List.keyfind(merged, capability, 0) do
      {_capability, spec} -> {spec, cache}
      nil -> cached_spec(capability, cache, context)
    end
  end

  defp cached_spec(capability, cache, {specs, graph, order}) do
    case Map.fetch(cache, capability) do
      {:ok, spec} ->
        {spec, cache}

      :error ->
        spec =
          case base_spec(specs, graph, order, capability) do
            {:ok, spec} -> spec
            {:error, _problem} -> nil
          end

        {spec, Map.put(cache, capability, spec)}
    end
  end

  ## Artifacts, leftovers and verification.md

  # Declared artifact paths, or two of their folders, equal ignoring ASCII
  # case but not equal.
  defp artifact_errors(paths) do
    clashes = case_clashes(paths)

    for path <- clashes do
      others = Enum.filter(clashes, &(&1 != path and case_clashes([path, &1]) != []))

      {path,
       "equal ignoring ASCII case to #{Enum.join(others, ", ")}, as a whole path or in a " <>
         "folder; a macOS or Windows checkout cannot hold both. Rename them apart"}
    end
  end

  @doc false
  @spec case_clashes([String.t()]) :: [String.t()]
  def case_clashes(paths) do
    prefix = byte_size(@artifacts)

    paths
    |> Enum.flat_map(fn path ->
      ends =
        for({i, _len} <- :binary.matches(path, "/"), i >= prefix, do: i) ++ [byte_size(path)]

      Enum.map(ends, fn finish ->
        spelled = binary_part(path, 0, finish)
        {String.downcase(spelled, :ascii), spelled, path}
      end)
    end)
    |> Enum.group_by(&elem(&1, 0))
    |> Enum.flat_map(fn {_folded, forms} ->
      if forms |> Enum.map(&elem(&1, 1)) |> Enum.uniq() |> length() > 1,
        do: Enum.map(forms, &elem(&1, 2)),
        else: []
    end)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp leftovers(files) do
    for path <- files |> Map.keys() |> Enum.sort_by(&String.split(&1, "/")),
        not String.starts_with?(path, @artifacts),
        {line, number} <- files[path] |> rust_lines() |> Enum.with_index(1),
        :binary.match(line, ["TBD", "TODO"]) != :nomatch,
        line |> String.split(~r/[^A-Za-z0-9]/) |> Enum.any?(&(&1 in ["TBD", "TODO"])),
        do: {path, "line #{number}: TBD or TODO; decide it, or name it in left_to_builder"}
  end

  # Rust's str::lines: split on \n, drop one trailing \r, no trailing empty line.
  defp rust_lines(text) do
    text
    |> String.split("\n")
    |> then(fn parts -> if List.last(parts) == "", do: Enum.drop(parts, -1), else: parts end)
    |> Enum.map(&String.replace_suffix(&1, "\r", ""))
  end

  defp stamp_errors(nil, _id), do: []

  defp stamp_errors("", _id),
    do: [{"verification.md", "is empty; write it with goodflows change verified"}]

  defp stamp_errors(text, id) do
    case front_matter(text) do
      {:error, problems} -> at("verification.md", problems)
      {:ok, fields} -> at("verification.md", stamp_field_errors(fields, id))
    end
  end

  defp stamp_field_errors(fields, id) do
    keys = fields |> Map.keys() |> Enum.sort()

    for(key <- keys, key not in @stamp_keys, do: "unknown field #{key}; remove it") ++
      for(key <- @stamp_keys, not Map.has_key?(fields, key), do: "#{key} is required") ++
      stamp_value_errors(fields, id) ++
      Enum.flat_map(["deltas", "files"], &hash_errors(&1, fields)) ++
      open_errors(fields)
  end

  defp stamp_value_errors(fields, id) do
    base = fields["base"]

    [
      fields["format"] != @verification && "format must be #{@verification}",
      (Map.has_key?(fields, "change") and fields["change"] != id) &&
        "change must be #{id}, the change's id",
      (Map.has_key?(fields, "base") and not (sha?(base, 40) or sha?(base, 64))) &&
        "base must be a full lowercase commit SHA"
    ]
    |> Enum.filter(& &1)
  end

  defp hash_errors(key, fields) do
    case Map.fetch(fields, key) do
      :error ->
        []

      {:ok, map} when is_map(map) ->
        for {name, hash} <- Enum.sort(map),
            not sha?(hash, 64),
            not (key == "files" and hash == nil),
            do: "#{key}[#{name}] must be a lowercase SHA-256" <> hash_hint(key)

      {:ok, _other} ->
        ["#{key} must be a mapping; write it as path: SHA-256 entries"]
    end
  end

  defp hash_hint("files"), do: ", or null for a deleted file"
  defp hash_hint(_key), do: ""

  defp open_errors(fields) do
    {open, errors} = list(fields, "open")

    errors ++
      for item <- open,
          not (is_binary(item) and String.trim(item) != ""),
          do: "open must list nonempty strings"
  end

  defp sha?(text, length),
    do: is_binary(text) and byte_size(text) == length and Regex.match?(~r/\A[0-9a-f]+\z/, text)
end
