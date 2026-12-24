defmodule GoodFlows.WorkflowRuns.Validator do
  @moduledoc """
  Validates a goodflows run-history document at `schema_version` 1.

  The allowlist mirrors goodci `Record` (`src/history.rs`), including the
  workflow-call fields added without a version bump: `parent_run_id` and
  `caller_job` together or not at all, and a result's `workflow` with an
  optional `child_run_id`. It also accepts the CLI upload envelope
  (goodflows `src/reporting/run_contract.rs`): an optional `source.branch`,
  an optional top-level `ci`, and an optional top-level `graph`. It also
  accepts an optional top-level `links` (goodflows `add-run-links`): an
  object with only `threads` and `tickets`, at least one of them. Optional
  keys are omit-only. Nullable keys are always present and may be null:
  a result's `command`, `exit_code` and `error`, a graph job's `command`,
  `partitions`, `timeout_secs` and `condition`, and a graph step's `shell`
  and `condition`. Any other key is unknown.

  When `graph` is present, its job names are unique, every `depends_on`
  entry names a graph job, dependencies have no cycle, and every result
  `name` is a graph job. A called workflow is referenced by
  `call.graph_sha256` and never inlined: `call` has exactly `workflow` and
  `graph_sha256`.

  `links.threads` entries are unique `https` URLs that must already be in
  the form `reqwest::Url` (WHATWG) serializes: no userinfo, query or
  fragment, only RFC 3986 `pchar` and `/` in the path, a lowercase host
  without `%`, a canonical IP host, no empty, zero-padded or 443 port, a
  nonempty path and no dot segment (including `%2e` spellings). Percent
  triplets are compared as written, never decoded or recased. A URL that
  is not in that form is `must be normalized`; it is never rewritten.
  `links.tickets` entries are printable ASCII other than `,` and unique
  ignoring ASCII case.

  Enforcement (contract v1) adds three omit-only fields. `execution` has
  exactly `scope`, `root_run_id`, `config_mode` and `config_layers`
  (`base`, `repo`, `local`). `base` is `applied`; only `local` may be
  `skipped_ci` or `skipped_sprite`; `base_only` allows only `absent` or
  `skipped_base_only` for `repo` and `local`, and `skipped_base_only`
  appears only under it; `reject_overrides` applies neither. `root_run_id`
  is `run_id` without `parent_run_id` and differs from it with one. With
  `execution`, every result has `executed`, and without it none does;
  `executed` is false for a skipped or unstarted result and, on a
  non-call result with `commands`, says whether a `command` entry ran.

  `requirements` needs `execution`, and a `diagnostic` scope needs it.
  `required` is the ordered union of the distinct `sources.config` then
  `sources.cli`. A diagnostic record is not enforced, incomplete, has a
  null `met` and empty `passed`, `out_of_scope` and `unmet`. An enforced
  record has a nonempty `required` that `passed`, `out_of_scope` and the
  unmet jobs split; `met` is whether `unmet` is empty and `complete`
  whether the scope is `full`, which has nothing out of scope. An
  out-of-scope job has no result. Every other required job has one
  result or partitions `1..count` of one count; it is `passed` when every
  instance passed and executed, and otherwise `unmet` holds exactly one
  entry per such instance, with that instance's partition and status and
  a reason that fits the status.

  `validate/1` takes a decoded document (`JsonDocument.decode/1`, or a
  plain map). It normalizes first, so duplicate keys, NUL characters and
  integers outside `±(2^53 - 1)` are fixed errors whose paths are cut back
  to contract keys. The structural pass then checks presence, types and
  bounds. Outcome consistency runs only when every result status is valid:
  a failed or timed-out result makes the outcome `failed`, else a
  cancelled result makes it `cancelled`, else `cancelled` is the signal
  snapshot, else it is `failed` exactly when enforced requirements are
  not met. The other cross-field rules run only on objects the structural
  pass found well formed.

  Instance caps live here: names are at most 64 bytes, `source.branch` and
  `ci.run_id` at most 256, `ci.url` and each thread URL at most 2,048,
  tickets 1 to 64, `command`, `error` and graph command and condition text
  at most 1,024 bytes, `requested_jobs`, `commands` and `graph.jobs` 1 to
  1,024 entries, `links.threads` and `links.tickets` 1 to 32 entries,
  each `requirements` list at most 1,024 entries,
  `depends_on` and `steps` at most 1,024 entries, and a partition count at
  most 64. Nesting deeper than
  `max_depth/0` (8) is rejected by the body plug's `JsonDocument.check_depth/2`
  before decode, not by this module. The same is true of the byte-size cap.

  The accepted document is the normalized body, returned with the column
  values copied out of it. `payload` is that document and `payload_digest`
  is `JsonDocument.digest/1` of it. `started_at` is parsed only after an
  exact `YYYY-MM-DDTHH:MM:SSZ` match, so offsets and fractional seconds are
  rejected rather than normalized. No submitted value is rewritten, and no
  error message contains one.
  """

  alias GoodFlows.JsonDocument
  alias GoodFlows.TestReports.Shape

  @max_depth 8
  @max_list_entries 1_024
  @max_text_bytes 1_024
  @max_name_bytes 64
  @max_branch_bytes 256
  @max_ci_run_id_bytes 256
  @max_url_bytes 2_048
  @max_partitions 64
  @max_links 32
  @max_ticket_bytes 64
  @max_port 65_535
  @max_rendered_errors 50
  @min_exit_code -2_147_483_648
  @max_exit_code 2_147_483_647

  @outcomes ~w(passed failed cancelled)
  @statuses ~w(passed failed skipped timed_out cancelled)
  @kinds ~w(condition command)
  @ci_providers ~w(github_actions)
  @condition_kinds ~w(expression shell)
  @partition_strategies ~w(index)
  @scopes ~w(diagnostic retry selected full)
  @config_modes ~w(layered base_only reject_overrides)
  @layer_states ~w(applied absent skipped_ci skipped_sprite skipped_base_only)
  @out_of_scope_reasons ~w(not_selected)
  @unmet_reasons ~w(failed timed_out cancelled skipped_condition skipped_dependency
                    skipped_fail_fast no_command_executed call_no_evidence)

  @uuid ~r/\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/
  @sha256 ~r/\A[0-9a-f]{64}\z/
  @commit ~r/\A(?:[0-9a-f]{40}|[0-9a-f]{64})\z/
  @started_at ~r/\A[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z\z/
  @ticket ~r/\A[!-+\--~]+\z/
  # Every byte an RFC 3986 `pchar` or `/`, every `%` a full triplet.
  @url_path ~r/\A(?:[A-Za-z0-9\-._~!$&'()*+,;=:@\/]|%[0-9A-Fa-f]{2})*\z/
  @dot_segments ~w(. %2e .. .%2e %2e. %2e%2e)
  # WHATWG "ends in a number": the last label is digits, or `0x` and hex.
  @numeric_label ~r/\A(?:[0-9]+|0[xX][0-9A-Fa-f]*)\z/
  @ipv4_octet "(?:25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])"
  @ipv4 Regex.compile!("\\A#{@ipv4_octet}(?:\\.#{@ipv4_octet}){3}\\z")

  @typedoc "Validation errors keyed by rendered JSON path."
  @type errors :: %{String.t() => [String.t()]}

  @typedoc """
  Values copied into `workflow_runs` columns. Absent omit-only fields are
  `nil`. `source_dirty` is `false` when the document sent `false`. `ci` is
  the document's `ci` object. `link_tickets` holds `links.tickets`
  ASCII-lowercased and `link_threads` holds `links.threads` as sent; both
  are `[]` when absent. `failed_jobs` holds the `name` of each `failed` or
  `timed_out` result, in result order with repeats; `parent_run_id` and
  `caller_job` are the calling run and job or `nil`. `execution_scope`,
  `root_run_id` and `config_mode` come from `execution`, and
  `requirements` is the `requirements` object as sent; each is `nil`
  when absent.
  """
  @type columns :: %{
          run_id: String.t(),
          workflow: String.t(),
          environment: String.t() | nil,
          outcome: String.t(),
          started_at: DateTime.t(),
          duration_ms: non_neg_integer(),
          parallelism: pos_integer(),
          max_in_flight: non_neg_integer(),
          graph_sha256: String.t(),
          source_commit: String.t() | nil,
          source_dirty: boolean() | nil,
          source_branch: String.t() | nil,
          ci: map() | nil,
          host: map(),
          link_tickets: [String.t()],
          link_threads: [String.t()],
          failed_jobs: [String.t()],
          parent_run_id: String.t() | nil,
          caller_job: String.t() | nil,
          execution_scope: String.t() | nil,
          root_run_id: String.t() | nil,
          config_mode: String.t() | nil,
          requirements: map() | nil
        }

  @doc "Maximum object and array nesting of a workflow-run body."
  @spec max_depth() :: pos_integer()
  def max_depth, do: @max_depth

  @doc "Maximum entries in `requested_jobs` and in a result's `commands`."
  @spec max_list_entries() :: pos_integer()
  def max_list_entries, do: @max_list_entries

  @doc "Maximum UTF-8 bytes of a result `command` or `error`."
  @spec max_text_bytes() :: pos_integer()
  def max_text_bytes, do: @max_text_bytes

  @doc "Maximum UTF-8 bytes of a name."
  @spec max_name_bytes() :: pos_integer()
  def max_name_bytes, do: @max_name_bytes

  @doc "Maximum `partition.count`, matching goodci `MAX_PARTITIONS`."
  @spec max_partitions() :: pos_integer()
  def max_partitions, do: @max_partitions

  @doc "Whether `value` is a lowercase canonical UUID, the rule for `run_id`."
  @spec canonical_uuid?(term()) :: boolean()
  def canonical_uuid?(value) when is_binary(value), do: Regex.match?(@uuid, value)
  def canonical_uuid?(_value), do: false

  @doc """
  Whether `value` follows the name rule: 1 to 64 UTF-8 bytes, no control
  characters, and not only whitespace.

  The rule is the `GoodFlows.TestReports.Shape` string check used for names
  in the document (`name/0`). Invalid UTF-8 is rejected here, because that
  check trims the string.
  """
  @spec valid_name?(term()) :: boolean()
  def valid_name?(value) when is_binary(value) do
    String.valid?(value) and Shape.check(value, name(), []) == []
  end

  def valid_name?(_value), do: false

  @doc "Whether `value` is `passed`, `failed` or `cancelled`."
  @spec valid_outcome?(term()) :: boolean()
  def valid_outcome?(value), do: value in @outcomes

  @doc "Whether `value` is an execution scope: `diagnostic`, `retry`, `selected` or `full`."
  @spec valid_scope?(term()) :: boolean()
  def valid_scope?(value), do: value in @scopes

  @doc "Whether `value` is 40 or 64 lowercase hex characters."
  @spec valid_commit?(term()) :: boolean()
  def valid_commit?(value) when is_binary(value), do: Regex.match?(@commit, value)
  def valid_commit?(_value), do: false

  @doc """
  Whether `value` follows the `source.branch` rule: 1 to 256 UTF-8 bytes
  and no control characters.
  """
  @spec valid_branch?(term()) :: boolean()
  def valid_branch?(value) when is_binary(value) do
    String.valid?(value) and Shape.check(value, branch(), []) == []
  end

  def valid_branch?(_value), do: false

  @doc "Whether `value` is 64 lowercase hex characters."
  @spec valid_graph_sha256?(term()) :: boolean()
  def valid_graph_sha256?(value) when is_binary(value), do: Regex.match?(@sha256, value)
  def valid_graph_sha256?(_value), do: false

  @doc """
  Whether `value` follows the ticket rule: 1 to 64 bytes of printable
  ASCII (`!` to `~`) other than `,`.
  """
  @spec valid_ticket?(term()) :: boolean()
  def valid_ticket?(value) when is_binary(value), do: Shape.check(value, ticket(), []) == []
  def valid_ticket?(_value), do: false

  @doc """
  Whether `value` is a thread URL already in normalized form (see the
  module documentation). It is checked as written, never rewritten.
  """
  @spec valid_thread_url?(term()) :: boolean()
  def valid_thread_url?(value), do: thread_url_errors(value, []) == []

  @doc """
  Renders `{path, message}` errors (as from `GoodFlows.JsonDocument.normalize/1`)
  against the document spec.

  A path that names a key outside the spec is cut back to the enclosing
  object, so a submitted key is never echoed. At most the first 50 errors
  are returned.
  """
  @spec render_errors([JsonDocument.error()]) :: errors()
  def render_errors(errors) when is_list(errors) do
    spec = document_spec()
    errors |> Enum.map(&contract_error(&1, spec)) |> render()
  end

  @doc """
  The `GoodFlows.TestReports.Shape` spec of a run-history document.
  Optional keys use `{:omit, spec}` (absent or a value, never null).
  Nullable keys use `{:nullable, spec}` and are required.
  """
  @spec document_spec() :: Shape.spec()
  def document_spec do
    {:object,
     %{
       "schema_version" => {:fun, &schema_version_errors/2, :schema_version},
       "workflow" => name(),
       "environment" => {:omit, name()},
       "requested_jobs" => {:omit, {:list, name(), min: 1, max: @max_list_entries}},
       "run_id" => uuid(),
       "parent_run_id" => {:omit, uuid()},
       "caller_job" => {:omit, name()},
       "started_at" => {:fun, &started_at_errors/2, :started_at},
       "outcome" => {:enum, @outcomes},
       "duration_ms" => nonneg(),
       "parallelism" => positive(),
       "graph_sha256" => {:string, format: @sha256},
       "max_in_flight" => nonneg(),
       "host" => host_spec(),
       "source" => {:omit, source_spec()},
       "ci" => {:omit, ci_spec()},
       "links" => {:omit, links_spec()},
       "results" => {:list, result_spec()},
       "graph" => {:omit, graph_spec()},
       "execution" => {:omit, execution_spec()},
       "requirements" => {:omit, requirements_spec()}
     }}
  end

  @doc """
  Validates a decoded document. Returns the normalized document and the
  values to copy into columns, or errors keyed by JSON path.
  """
  @spec validate(term()) :: {:ok, map(), columns()} | {:error, {:invalid, errors()}}
  def validate(document) do
    case normalize(document) do
      {:ok, document} -> check(document)
      {:error, errors} -> invalid(errors)
    end
  end

  defp normalize(document) do
    case JsonDocument.normalize(document) do
      {:ok, map} when is_map(map) ->
        {:ok, map}

      {:ok, _other} ->
        {:error, [{[], "must be a JSON object"}]}

      {:error, errors} ->
        spec = document_spec()
        {:error, Enum.map(errors, &contract_error(&1, spec))}
    end
  end

  defp check(document) do
    spec = document_spec()

    errors =
      document
      |> Shape.check(spec, [])
      |> merge_errors(cross_field_errors(document), spec)

    case errors do
      [] -> {:ok, document, columns(document)}
      errors -> invalid(errors)
    end
  end

  defp invalid(errors), do: {:error, {:invalid, render(errors)}}

  defp render(errors) do
    errors
    |> Enum.take(@max_rendered_errors)
    |> Enum.reduce(%{}, fn {path, message}, acc ->
      Map.update(acc, JsonDocument.render_path(path), [message], &Enum.uniq(&1 ++ [message]))
    end)
  end

  # A normalize error can name a submitted key. Keep the path only while
  # every key is one the spec defines, so the error lands on the enclosing
  # object and the key is never echoed.
  defp contract_error({path, message}, spec), do: {contract_path(path, spec, []), message}

  defp contract_path([], _spec, kept), do: Enum.reverse(kept)

  defp contract_path([key | rest], {:object, fields}, kept) when is_binary(key) do
    case Map.fetch(fields, key) do
      {:ok, spec} -> contract_path(rest, unwrap(spec), [key | kept])
      :error -> Enum.reverse(kept)
    end
  end

  defp contract_path([index | rest], {:list, spec}, kept) when is_integer(index),
    do: contract_path(rest, unwrap(spec), [index | kept])

  defp contract_path([index | rest], {:list, spec, _opts}, kept) when is_integer(index),
    do: contract_path(rest, unwrap(spec), [index | kept])

  defp contract_path([key | rest], {:fun, _fun, :partition}, kept) when key in ~w(index count),
    do: contract_path(rest, positive(), [key | kept])

  defp contract_path(_path, _spec, kept), do: Enum.reverse(kept)

  defp unwrap({:omit, spec}), do: spec
  defp unwrap({:nullable, spec}), do: spec
  defp unwrap(spec), do: spec

  defp columns(document) do
    {:ok, started_at, 0} = DateTime.from_iso8601(document["started_at"])
    source = document["source"]

    %{
      run_id: document["run_id"],
      workflow: document["workflow"],
      environment: Map.get(document, "environment"),
      outcome: document["outcome"],
      started_at: started_at,
      duration_ms: document["duration_ms"],
      parallelism: document["parallelism"],
      max_in_flight: document["max_in_flight"],
      graph_sha256: document["graph_sha256"],
      source_commit: source_value(source, "commit"),
      source_dirty: source_value(source, "dirty"),
      source_branch: source_value(source, "branch"),
      ci: Map.get(document, "ci"),
      host: document["host"],
      link_tickets: document |> link_list("tickets") |> Enum.map(&String.downcase(&1, :ascii)),
      link_threads: link_list(document, "threads"),
      failed_jobs: for(result <- document["results"], failed_status?(result), do: result["name"]),
      parent_run_id: Map.get(document, "parent_run_id"),
      caller_job: Map.get(document, "caller_job"),
      execution_scope: execution_value(document, "scope"),
      root_run_id: execution_value(document, "root_run_id"),
      config_mode: execution_value(document, "config_mode"),
      requirements: Map.get(document, "requirements")
    }
  end

  defp execution_value(%{"execution" => execution}, key), do: execution[key]
  defp execution_value(_document, _key), do: nil

  defp link_list(%{"links" => links}, key), do: Map.get(links, key, [])
  defp link_list(_document, _key), do: []

  defp source_value(source, key) when is_map(source), do: Map.get(source, key)
  defp source_value(_source, _key), do: nil

  # Pair and outcome errors are not produced by the field walk. Insert each
  # one at its path so the 50-error cap keeps document order: `outcome`
  # before `results`, and `results[0].child_run_id` before later statuses.
  #
  # Only the first 50 structural errors can appear in that cap, so the
  # merge starts from that prefix. Each insert is capped again: a later
  # orphan must not make the walk grow with the result count. The kept
  # set matches merging the full lists and then taking 50.
  defp cross_field_errors(document) do
    pair_errors(document) ++
      outcome_errors(document) ++
      graph_errors(document) ++
      links_errors(document) ++
      execution_errors(document) ++ executed_errors(document) ++ requirements_errors(document)
  end

  defp merge_errors(structural, extra, spec) do
    structural
    |> Enum.take(@max_rendered_errors)
    |> merge_capped(extra, spec)
  end

  defp merge_capped(errors, extra, spec) do
    Enum.reduce(extra, errors, fn error, kept ->
      error |> insert_error(kept, spec) |> Enum.take(@max_rendered_errors)
    end)
  end

  defp insert_error({path, _message} = error, errors, spec) do
    {earlier, later} =
      Enum.split_while(errors, fn {other, _} -> compare_paths(other, path, spec) != :gt end)

    earlier ++ [error | later]
  end

  defp compare_paths(left, right, spec), do: compare_segments(left, right, spec)

  defp compare_segments([], [], _spec), do: :eq
  defp compare_segments([], _right, _spec), do: :gt
  defp compare_segments(_left, [], _spec), do: :lt

  defp compare_segments([same | left], [same | right], spec) do
    compare_segments(left, right, nested_spec(spec, same))
  end

  defp compare_segments([left | _], [right | _], _spec)
       when is_integer(left) and is_integer(right) do
    if left < right, do: :lt, else: :gt
  end

  defp compare_segments([left | _], [right | _], {:object, fields})
       when is_binary(left) and is_binary(right) do
    compare_keys(left, right, Map.keys(fields))
  end

  defp compare_segments([left | _], [right | _], _spec) do
    if left < right, do: :lt, else: :gt
  end

  defp compare_keys(left, right, keys) do
    left_at = Enum.find_index(keys, &(&1 == left))
    right_at = Enum.find_index(keys, &(&1 == right))

    cond do
      left_at == right_at -> :eq
      is_nil(left_at) -> :gt
      is_nil(right_at) -> :lt
      left_at < right_at -> :lt
      true -> :gt
    end
  end

  defp nested_spec({:object, fields}, key) when is_binary(key) do
    case Map.fetch(fields, key) do
      {:ok, spec} -> unwrap(spec)
      :error -> nil
    end
  end

  defp nested_spec({:list, spec}, index) when is_integer(index), do: unwrap(spec)
  defp nested_spec({:list, spec, _opts}, index) when is_integer(index), do: unwrap(spec)
  defp nested_spec({:fun, _fun, :partition}, key) when key in ~w(index count), do: positive()
  defp nested_spec(_spec, _segment), do: nil

  defp pair_errors(document) do
    caller_pair(document) ++ child_pairs(Map.get(document, "results"))
  end

  defp caller_pair(document) do
    parent = Map.get(document, "parent_run_id", :absent)
    caller = Map.get(document, "caller_job", :absent)

    cond do
      present?(parent) and not present?(caller) -> [{["parent_run_id"], "is invalid"}]
      present?(caller) and not present?(parent) -> [{["caller_job"], "is invalid"}]
      true -> []
    end
  end

  defp child_pairs(results) when is_list(results) do
    results |> Enum.with_index() |> Enum.flat_map(&child_pair/1)
  end

  defp child_pairs(_results), do: []

  defp child_pair({result, index}) when is_map(result) do
    child = Map.get(result, "child_run_id", :absent)
    workflow = Map.get(result, "workflow", :absent)

    if present?(child) and not present?(workflow),
      do: [{["results", index, "child_run_id"], "is invalid"}],
      else: []
  end

  defp child_pair(_other), do: []

  defp present?(:absent), do: false
  defp present?(nil), do: false
  defp present?(_value), do: true

  defp outcome_errors(%{"outcome" => outcome, "results" => results} = document)
       when outcome in @outcomes and is_list(results) do
    if Enum.all?(results, &valid_status?/1),
      do: outcome_consistency(outcome, results, requirement_verdict(document)),
      else: []
  end

  defp outcome_errors(_document), do: []

  defp valid_status?(%{"status" => status}) when status in @statuses, do: true
  defp valid_status?(_result), do: false

  # A failure decides first, then a cancellation. A cancelled outcome with
  # neither is the signal snapshot. Otherwise the outcome is `failed`
  # exactly when enforced requirements are not met; unreadable
  # requirements leave that last case unchecked.
  defp outcome_consistency(outcome, results, verdict) do
    expected =
      cond do
        Enum.any?(results, &failed_status?/1) -> "failed"
        Enum.any?(results, &(&1["status"] == "cancelled")) -> "cancelled"
        outcome == "cancelled" -> outcome
        verdict == :unknown -> outcome
        true -> verdict
      end

    if outcome == expected, do: [], else: [{["outcome"], "is invalid"}]
  end

  defp requirement_verdict(document) do
    case Map.fetch(document, "requirements") do
      :error ->
        "passed"

      {:ok, requirements} ->
        cond do
          not valid_shape?(requirements, requirements_spec()) -> :unknown
          requirements["enforced"] and requirements["met"] == false -> "failed"
          true -> "passed"
        end
    end
  end

  defp valid_shape?(value, spec), do: Shape.check(value, spec, []) == []

  defp failed_status?(%{"status" => status}), do: status in ["failed", "timed_out"]

  # Layer and root rules run once `execution` itself is well formed.
  defp execution_errors(%{"execution" => execution} = document) do
    if valid_shape?(execution, execution_spec()),
      do: layer_errors(execution) ++ root_errors(execution, document),
      else: []
  end

  defp execution_errors(_document), do: []

  defp layer_errors(%{"config_mode" => mode, "config_layers" => layers}) do
    for layer <- ~w(base repo local),
        not layer_allowed?(layer, layers[layer], mode),
        do: {["execution", "config_layers", layer], "is invalid"}
  end

  defp layer_allowed?("base", state, _mode), do: state == "applied"

  defp layer_allowed?(layer, state, mode) do
    in_mode =
      case mode do
        "base_only" -> state in ~w(absent skipped_base_only)
        "reject_overrides" -> state not in ~w(applied skipped_base_only)
        "layered" -> state != "skipped_base_only"
      end

    in_mode and (layer == "local" or state not in ~w(skipped_ci skipped_sprite))
  end

  # A root run is its own root; a called run names a different root.
  defp root_errors(%{"root_run_id" => root}, %{"run_id" => run_id} = document) do
    parent = Map.get(document, "parent_run_id")

    cond do
      not canonical_uuid?(run_id) -> []
      is_nil(parent) and root != run_id -> [{["execution", "root_run_id"], "is invalid"}]
      not is_nil(parent) and root == run_id -> [{["execution", "root_run_id"], "is invalid"}]
      true -> []
    end
  end

  defp root_errors(_execution, _document), do: []

  # `executed` is required on every result of a record with `execution`
  # and absent from every result of one without. Each well-formed result
  # is checked on its own.
  defp executed_errors(%{"results" => results} = document) when is_list(results) do
    enforced = Map.has_key?(document, "execution")

    for {result, i} <- Enum.with_index(results),
        is_map(result),
        valid_shape?(result, result_spec()),
        not executed_valid?(result, enforced),
        do: {["results", i, "executed"], executed_message(result, enforced)}
  end

  defp executed_errors(_document), do: []

  defp executed_message(result, true) when not is_map_key(result, "executed"), do: "is required"
  defp executed_message(_result, _enforced), do: "is invalid"

  defp executed_valid?(result, enforced) do
    case Map.fetch(result, "executed") do
      :error -> not enforced
      {:ok, _executed} when not enforced -> false
      {:ok, executed} -> executed_consistent?(result, executed)
    end
  end

  defp executed_consistent?(result, executed) do
    cond do
      executed and (result["status"] == "skipped" or not result["started"]) -> false
      Map.has_key?(result, "workflow") or not Map.has_key?(result, "commands") -> true
      true -> executed == Enum.any?(result["commands"], &(&1["kind"] == "command"))
    end
  end

  # `requirements` needs `execution`, and a diagnostic run must send it.
  # The set rules read `execution`, `requirements` and every result, so
  # they run only when all three are well formed.
  defp requirements_errors(document) do
    case {Map.fetch(document, "execution"), Map.fetch(document, "requirements")} do
      {:error, {:ok, _requirements}} ->
        [{["requirements"], "is invalid"}]

      {{:ok, %{"scope" => "diagnostic"} = execution}, :error} ->
        if valid_shape?(execution, execution_spec()),
          do: [{["requirements"], "is required"}],
          else: []

      {{:ok, execution}, {:ok, requirements}} ->
        if valid_shape?(execution, execution_spec()) and
             valid_shape?(requirements, requirements_spec()) and
             results_valid?(document),
           do: requirement_set_errors(execution["scope"], requirements, document["results"]),
           else: []

      _other ->
        []
    end
  end

  defp results_valid?(%{"results" => results}) when is_list(results),
    do: Enum.all?(results, &valid_shape?(&1, result_spec()))

  defp results_valid?(_document), do: false

  defp requirement_set_errors(scope, requirements, results) do
    {coverage_ok, unmet_errors} =
      if requirements["enforced"],
        do: coverage(requirements, results),
        else: {true, []}

    set_ok =
      sources_ok?(requirements) and requirements["enforced"] == (scope != "diagnostic") and
        flags_ok?(scope, requirements) and coverage_ok

    if set_ok, do: unmet_errors, else: [{["requirements"], "is invalid"} | unmet_errors]
  end

  defp sources_ok?(%{"sources" => %{"config" => config, "cli" => cli}, "required" => required}),
    do: distinct?(config) and distinct?(cli) and required == Enum.uniq(config ++ cli)

  defp flags_ok?("diagnostic", requirements) do
    requirements["complete"] == false and is_nil(requirements["met"]) and
      requirements["passed"] == [] and requirements["out_of_scope"] == [] and
      requirements["unmet"] == []
  end

  defp flags_ok?(scope, %{"met" => met, "unmet" => unmet} = requirements) do
    requirements["required"] != [] and is_boolean(met) and met == (unmet == []) and
      requirements["complete"] == (scope == "full") and
      (scope != "full" or requirements["out_of_scope"] == [])
  end

  defp distinct?(list), do: length(Enum.uniq(list)) == length(list)

  # Returns whether the sets cover `required` as the results show, and
  # the errors of single unmet entries. `passed`, `out_of_scope` and the
  # unmet jobs split `required`; an out-of-scope job has no result, and
  # every other required job has a continuous set of instances.
  defp coverage(requirements, results) do
    passed = requirements["passed"]
    out_of_scope = Enum.map(requirements["out_of_scope"], & &1["job"])
    unmet_jobs = requirements["unmet"] |> Enum.map(& &1["job"]) |> Enum.uniq()
    by_name = Enum.group_by(results, & &1["name"])
    in_scope = Enum.reject(requirements["required"], &(&1 in out_of_scope))

    instances =
      for name <- in_scope, continuous?(by_name[name]), into: %{}, do: {name, by_name[name]}

    {matched, unmet_errors, extra} = match_unmet(requirements["unmet"], instances)

    ok =
      split_ok?(requirements["required"], passed, out_of_scope, unmet_jobs) and
        evidence_ok?(by_name, out_of_scope, passed ++ unmet_jobs) and
        map_size(instances) == length(in_scope) and not extra and
        verdicts_ok?(instances, passed, matched)

    {ok, unmet_errors}
  end

  defp split_ok?(required, passed, out_of_scope, unmet_jobs) do
    distinct?(passed) and distinct?(out_of_scope) and
      partition_of?(MapSet.new(required), [passed, out_of_scope, unmet_jobs])
  end

  defp evidence_ok?(by_name, out_of_scope, in_scope_jobs) do
    not Enum.any?(out_of_scope, &Map.has_key?(by_name, &1)) and
      Enum.all?(in_scope_jobs, &Map.has_key?(by_name, &1))
  end

  # `passed` names the jobs whose instances all passed and executed, and
  # every other instance matched one unmet entry.
  defp verdicts_ok?(instances, passed, matched) do
    passing =
      for {name, list} <- instances, Enum.all?(list, &passing?/1), into: MapSet.new(), do: name

    failing = for {_name, list} <- instances, instance <- list, not passing?(instance), do: 1

    MapSet.new(passed) == passing and MapSet.size(matched) == length(failing)
  end

  defp partition_of?(required, sets) do
    sets = Enum.map(sets, &MapSet.new/1)
    union = Enum.reduce(sets, MapSet.new(), &MapSet.union/2)

    MapSet.equal?(union, required) and
      Enum.sum(Enum.map(sets, &MapSet.size/1)) == MapSet.size(union)
  end

  defp passing?(result), do: result["status"] == "passed" and result["executed"] == true

  # One unpartitioned instance, or partitions 1..count of one count.
  defp continuous?([%{"partition" => %{"count" => count}} | _rest] = list) do
    length(list) == count and
      Enum.all?(list, &match?(%{"partition" => %{"count" => ^count}}, &1)) and
      list |> Enum.map(& &1["partition"]["index"]) |> Enum.sort() == Enum.to_list(1..count)
  end

  defp continuous?([result]), do: not Map.has_key?(result, "partition")
  defp continuous?(_list), do: false

  # Each unmet entry must name one failing instance of an in-scope job,
  # once. An entry for a passing instance, or a repeat, is `extra`.
  defp match_unmet(unmet, instances) do
    unmet
    |> Enum.with_index()
    |> Enum.reduce({MapSet.new(), [], false}, fn {entry, i}, {matched, errors, extra} ->
      case instances |> Map.get(entry["job"]) |> find_instance(entry, i) do
        :skip ->
          {matched, errors, extra}

        {:error, error} ->
          {matched, [error | errors], extra}

        {:ok, key, instance} ->
          repeat = passing?(instance) or MapSet.member?(matched, key)

          {MapSet.put(matched, key), Enum.reverse(entry_errors(entry, instance, i)) ++ errors,
           extra or repeat}
      end
    end)
    |> then(fn {matched, errors, extra} -> {matched, Enum.reverse(errors), extra} end)
  end

  defp find_instance(nil, _entry, _i), do: :skip

  defp find_instance([%{"partition" => %{"count" => count}} | _rest] = list, entry, i) do
    case entry do
      %{"partition" => %{"index" => index, "count" => ^count}} ->
        instance = Enum.find(list, &(&1["partition"]["index"] == index))
        {:ok, {entry["job"], index}, instance}

      %{"partition" => _partition} ->
        {:error, {["requirements", "unmet", i, "partition"], "is invalid"}}

      _unpartitioned ->
        {:error, {["requirements", "unmet", i], "is invalid"}}
    end
  end

  defp find_instance([instance], entry, i) do
    if Map.has_key?(entry, "partition"),
      do: {:error, {["requirements", "unmet", i, "partition"], "is invalid"}},
      else: {:ok, {entry["job"], nil}, instance}
  end

  defp entry_errors(%{"status" => status, "reason" => reason}, instance, i) do
    cond do
      status != instance["status"] -> [{["requirements", "unmet", i, "status"], "is invalid"}]
      reason in unmet_reasons(instance) -> []
      true -> [{["requirements", "unmet", i, "reason"], "is invalid"}]
    end
  end

  defp unmet_reasons(%{"status" => "skipped"}),
    do: ~w(skipped_condition skipped_dependency skipped_fail_fast)

  defp unmet_reasons(%{"status" => "passed"} = result) do
    if Map.has_key?(result, "workflow"), do: ["call_no_evidence"], else: ["no_command_executed"]
  end

  defp unmet_reasons(%{"status" => status}), do: [status]

  # Graph consistency runs once `graph.jobs` is a list within bounds whose
  # jobs all have a string `name` and a list of string `depends_on`. A
  # cycle is looked for only when names are unique and every dependency
  # is known, so each dependency resolves to one job.
  defp graph_errors(%{"graph" => %{"jobs" => jobs}} = document)
       when is_list(jobs) and jobs != [] and length(jobs) <= @max_list_entries do
    if Enum.all?(jobs, &graph_job_shape?/1),
      do: graph_consistency(jobs, Map.get(document, "results")),
      else: []
  end

  defp graph_errors(_document), do: []

  defp graph_job_shape?(%{"name" => name, "depends_on" => deps})
       when is_binary(name) and is_list(deps),
       do: Enum.all?(deps, &is_binary/1)

  defp graph_job_shape?(_job), do: false

  defp graph_consistency(jobs, results) do
    jobs = Enum.with_index(jobs)
    {index, duplicates} = Enum.reduce(jobs, {%{}, []}, &index_job/2)
    unknown = unknown_dependencies(jobs, index)

    cycle =
      if duplicates == [] and unknown == [], do: cycle_errors(jobs, index), else: []

    Enum.reverse(duplicates) ++ unknown ++ cycle ++ unknown_results(results, index)
  end

  defp index_job({%{"name" => name}, i}, {index, duplicates}) do
    if Map.has_key?(index, name),
      do: {index, [{["graph", "jobs", i, "name"], "must be unique"} | duplicates]},
      else: {Map.put(index, name, i), duplicates}
  end

  defp unknown_dependencies(jobs, index) do
    for {%{"depends_on" => deps}, i} <- jobs,
        {dep, j} <- Enum.with_index(deps),
        not Map.has_key?(index, dep),
        do: {["graph", "jobs", i, "depends_on", j], "must name a graph job"}
  end

  defp unknown_results(results, index) when is_list(results) do
    for {%{"name" => name}, i} <- Enum.with_index(results),
        is_binary(name),
        not Map.has_key?(index, name),
        do: {["results", i, "name"], "must name a graph job"}
  end

  defp unknown_results(_results, _index), do: []

  # Depth-first search. The error is on the `depends_on` of the job whose
  # dependency closes the cycle, as goodflows reports it.
  defp cycle_errors(jobs, index) do
    edges =
      Map.new(jobs, fn {%{"depends_on" => deps}, i} -> {i, Enum.map(deps, &index[&1])} end)

    result =
      Enum.reduce_while(0..(map_size(edges) - 1), %{}, fn node, colors ->
        case visit(node, edges, colors) do
          {:ok, colors} -> {:cont, colors}
          {:cycle, _node} = cycle -> {:halt, cycle}
        end
      end)

    case result do
      {:cycle, node} -> [{["graph", "jobs", node, "depends_on"], "must not form a cycle"}]
      _colors -> []
    end
  end

  defp visit(node, edges, colors) do
    case colors do
      %{^node => :done} -> {:ok, colors}
      _unseen -> visit_deps(node, edges, Map.put(colors, node, :active))
    end
  end

  defp visit_deps(node, edges, colors) do
    edges
    |> Map.fetch!(node)
    |> Enum.reduce_while({:ok, colors}, fn dep, {:ok, colors} ->
      if colors[dep] == :active,
        do: {:halt, {:cycle, node}},
        else: dep |> visit(edges, colors) |> continue_visit()
    end)
    |> case do
      {:ok, colors} -> {:ok, Map.put(colors, node, :done)}
      cycle -> cycle
    end
  end

  defp continue_visit({:ok, _colors} = ok), do: {:cont, ok}
  defp continue_visit(cycle), do: {:halt, cycle}

  # An object with neither list is empty. Repeats are looked for only in
  # a list within bounds whose entries are all valid, so a structural
  # error is not reported twice. Tickets compare ignoring ASCII case;
  # thread URLs are already normalized and compare exactly.
  @doc """
  Cross-entry `links` checks of a document that has `links`: an empty
  object, and repeated thread URLs or tickets (ignoring ASCII case).
  Errors have forward paths starting at `links`. Change request bodies
  reuse it with `links_spec/0`.
  """
  @spec links_errors(map()) :: [JsonDocument.error()]
  def links_errors(%{"links" => links}) when is_map(links) do
    empty =
      if Map.has_key?(links, "threads") or Map.has_key?(links, "tickets"),
        do: [],
        else: [{["links"], "must not be empty"}]

    empty ++
      repeats(links, "threads", &valid_thread_url?/1, & &1) ++
      repeats(links, "tickets", &valid_ticket?/1, &String.downcase(&1, :ascii))
  end

  def links_errors(_document), do: []

  defp repeats(links, key, valid?, compare_as) do
    with {:ok, list} when is_list(list) and list != [] and length(list) <= @max_links <-
           Map.fetch(links, key),
         true <- Enum.all?(list, valid?) do
      list |> Enum.map(compare_as) |> repeat_errors(key)
    else
      _other -> []
    end
  end

  defp repeat_errors(values, key) do
    {errors, _seen} =
      values
      |> Enum.with_index()
      |> Enum.reduce({[], MapSet.new()}, fn {value, i}, {errors, seen} ->
        if MapSet.member?(seen, value),
          do: {[{["links", key, i], "must be unique"} | errors], seen},
          else: {errors, MapSet.put(seen, value)}
      end)

    Enum.reverse(errors)
  end

  defp name, do: {:string, min: 1, max: @max_name_bytes, no_control: true, non_blank: true}
  defp uuid, do: {:string, format: @uuid}
  defp nonneg, do: {:int, 0}
  defp positive, do: {:int, 1}
  defp text, do: {:string, max: @max_text_bytes}

  defp host_spec do
    {:object,
     %{
       "os" => name(),
       "arch" => name(),
       "logical_cpus" => positive(),
       "mem_total_bytes" => {:omit, nonneg()},
       "mem_available_bytes" => {:omit, nonneg()}
     }}
  end

  defp branch, do: {:string, min: 1, max: @max_branch_bytes, no_control: true}

  defp source_spec do
    {:object,
     %{
       "commit" => {:string, format: @commit},
       "dirty" => {:omit, :boolean},
       "branch" => {:omit, branch()}
     }}
  end

  defp ci_spec do
    {:object,
     %{
       "provider" => {:enum, @ci_providers},
       "event" => {:omit, name()},
       "run_id" => {:omit, {:string, min: 1, max: @max_ci_run_id_bytes, no_control: true}},
       "attempt" => {:omit, positive()},
       "pull_request" => {:omit, positive()},
       "runner" => {:omit, name()},
       "url" => {:omit, {:fun, &ci_url_errors/2, :ci_url}}
     }}
  end

  @doc "The `GoodFlows.TestReports.Shape` spec of a `links` object."
  @spec links_spec() :: Shape.spec()
  def links_spec do
    {:object,
     %{
       "threads" =>
         {:omit, {:list, {:fun, &thread_url_errors/2, :thread_url}, min: 1, max: @max_links}},
       "tickets" => {:omit, {:list, ticket(), min: 1, max: @max_links}}
     }}
  end

  defp ticket, do: {:string, min: 1, max: @max_ticket_bytes, format: @ticket}

  defp graph_spec do
    {:object, %{"jobs" => {:list, graph_job_spec(), min: 1, max: @max_list_entries}}}
  end

  defp graph_job_spec do
    {:object,
     %{
       "name" => name(),
       "command" => {:nullable, text()},
       "depends_on" => {:list, name(), max: @max_list_entries},
       "partitions" => {:nullable, graph_partitions_spec()},
       "timeout_secs" => {:nullable, positive()},
       "shell" => :boolean,
       "condition" => {:nullable, condition_spec()},
       "steps" => {:list, graph_step_spec(), max: @max_list_entries},
       "call" => {:omit, call_spec()}
     }}
  end

  defp graph_partitions_spec do
    {:object,
     %{
       "count" => {:fun, &partition_count_errors/2, :partition_count},
       "strategy" => {:enum, @partition_strategies}
     }}
  end

  defp condition_spec, do: {:object, %{"kind" => {:enum, @condition_kinds}, "text" => text()}}

  defp graph_step_spec do
    {:object,
     %{
       "id" => name(),
       "command" => text(),
       "shell" => {:nullable, :boolean},
       "condition" => {:nullable, condition_spec()}
     }}
  end

  # A called workflow is referenced by its graph hash, never inlined.
  defp call_spec do
    {:object, %{"workflow" => name(), "graph_sha256" => {:string, format: @sha256}}}
  end

  defp result_spec do
    {:object,
     %{
       "name" => name(),
       "partition" => {:omit, {:fun, &partition_errors/2, :partition}},
       "workflow" => {:omit, name()},
       "child_run_id" => {:omit, uuid()},
       "status" => {:enum, @statuses},
       "exit_code" => {:nullable, {:fun, &exit_code_errors/2, :exit_code}},
       "command" => {:nullable, text()},
       "error" => {:nullable, text()},
       "duration_ms" => nonneg(),
       "started" => :boolean,
       "blocked_ms" => nonneg(),
       "queued_ms" => nonneg(),
       "executed" => {:omit, :boolean},
       "commands" => {:omit, {:list, command_spec(), min: 1, max: @max_list_entries}}
     }}
  end

  defp execution_spec do
    {:object,
     %{
       "scope" => {:enum, @scopes},
       "root_run_id" => uuid(),
       "config_mode" => {:enum, @config_modes},
       "config_layers" =>
         {:object,
          %{
            "base" => {:enum, @layer_states},
            "repo" => {:enum, @layer_states},
            "local" => {:enum, @layer_states}
          }}
     }}
  end

  defp requirements_spec do
    names = {:list, name(), max: @max_list_entries}

    {:object,
     %{
       "enforced" => :boolean,
       "complete" => :boolean,
       "met" => {:nullable, :boolean},
       "sources" => {:object, %{"config" => names, "cli" => names}},
       "required" => names,
       "passed" => names,
       "out_of_scope" => {:list, out_of_scope_spec(), max: @max_list_entries},
       "unmet" => {:list, unmet_spec(), max: @max_list_entries}
     }}
  end

  defp out_of_scope_spec do
    {:object, %{"job" => name(), "reason" => {:enum, @out_of_scope_reasons}}}
  end

  defp unmet_spec do
    {:object,
     %{
       "job" => name(),
       "partition" => {:omit, {:fun, &partition_errors/2, :partition}},
       "status" => {:enum, @statuses},
       "reason" => {:enum, @unmet_reasons}
     }}
  end

  defp command_spec do
    {:object,
     %{
       "kind" => {:enum, @kinds},
       "step" => {:omit, name()},
       "wall_ms" => nonneg(),
       "cpu_user_ms" => {:omit, nonneg()},
       "cpu_system_ms" => {:omit, nonneg()},
       "peak_rss_bytes" => {:omit, positive()}
     }}
  end

  defp schema_version_errors(1, _path), do: []
  defp schema_version_errors(value, path) when is_integer(value), do: [{path, "is invalid"}]
  defp schema_version_errors(_value, path), do: [{path, "must be an integer"}]

  defp started_at_errors(value, path) when is_binary(value) do
    if started_at_valid?(value), do: [], else: [{path, "is invalid"}]
  end

  defp started_at_errors(_value, path), do: [{path, "must be a string"}]

  defp started_at_valid?(value) do
    Regex.match?(@started_at, value) and match?({:ok, _datetime, 0}, DateTime.from_iso8601(value))
  end

  defp exit_code_errors(value, _path)
       when is_integer(value) and value in @min_exit_code..@max_exit_code,
       do: []

  defp exit_code_errors(value, path) when is_integer(value), do: [{path, "is invalid"}]
  defp exit_code_errors(_value, path), do: [{path, "must be an integer"}]

  defp partition_count_errors(value, _path)
       when is_integer(value) and value in 1..@max_partitions,
       do: []

  defp partition_count_errors(value, path) when is_integer(value) and value < 1,
    do: [{path, "must be a positive integer"}]

  defp partition_count_errors(value, path) when is_integer(value), do: [{path, "is invalid"}]
  defp partition_count_errors(_value, path), do: [{path, "must be an integer"}]

  # An absolute `https` URL with a host. goodflows builds it from GitHub
  # Actions variables that allow no spaces or control characters.
  defp ci_url_errors(value, path) when is_binary(value) do
    cond do
      byte_size(value) > @max_url_bytes -> [{path, "is too long"}]
      https_url?(value) -> []
      true -> [{path, "is invalid"}]
    end
  end

  defp ci_url_errors(_value, path), do: [{path, "must be a string"}]

  defp https_url?(value) do
    case URI.new(value) do
      {:ok, %URI{scheme: "https", host: host}} when is_binary(host) and host != "" -> true
      _other -> false
    end
  end

  # Design D2: the URL must already equal its `reqwest::Url` (WHATWG)
  # serialization. It is checked as written and never rewritten, and
  # percent triplets are never decoded or recased. `URI.new/1` accepts
  # `%zz` and a trailing `%` in a path, so the path rule is checked here.
  defp thread_url_errors(value, path) when is_binary(value) do
    if byte_size(value) > @max_url_bytes,
      do: [{path, "is too long"}],
      else: thread_url_form_errors(value, path)
  end

  defp thread_url_errors(_value, path), do: [{path, "must be a string"}]

  defp thread_url_form_errors(value, path) do
    case parse_thread_url(value) do
      {:ok, uri} ->
        if normalized_url?(value, uri), do: [], else: [{path, "must be normalized"}]

      :error ->
        [{path, "is invalid"}]
    end
  end

  defp parse_thread_url("https://" <> _rest = value) do
    with {:ok, %URI{host: host, port: port, userinfo: nil, query: nil, fragment: nil} = uri}
         when is_binary(host) and host != "" and is_integer(port) and port <= @max_port <-
           URI.new(value),
         true <- Regex.match?(@url_path, uri.path || "") do
      {:ok, uri}
    else
      _other -> :error
    end
  end

  defp parse_thread_url(_value), do: :error

  # `URI.to_string/1` drops an empty or 443 port and unpads a port, so a
  # round trip catches `:`, `:443`, `:0443` and `:080`.
  defp normalized_url?(value, %URI{host: host, path: path} = uri) do
    URI.to_string(uri) == value and is_binary(path) and path != "" and
      not Enum.any?(String.split(path, "/"), &dot_segment?/1) and
      not Regex.match?(~r/[A-Z%]/, host) and canonical_ip_host?(host)
  end

  defp dot_segment?(segment), do: String.downcase(segment, :ascii) in @dot_segments

  # `URI` strips the brackets of an IPv6 host, and a reg-name has no `:`.
  defp canonical_ip_host?(host) do
    cond do
      String.contains?(host, ":") -> canonical_ipv6?(host)
      ends_in_number?(host) -> Regex.match?(@ipv4, host)
      true -> true
    end
  end

  defp ends_in_number?(host) do
    last =
      case host |> String.split(".") |> Enum.reverse() do
        ["", label | _rest] -> label
        [label | _rest] -> label
      end

    Regex.match?(@numeric_label, last)
  end

  defp canonical_ipv6?(host) do
    case :inet.parse_ipv6strict_address(String.to_charlist(host)) do
      {:ok, address} -> ipv6_string(Tuple.to_list(address)) == host
      {:error, _reason} -> false
    end
  end

  # WHATWG IPv6 serialization: lowercase hex without leading zeros, the
  # first longest run of two or more zero pieces as `::`, no dotted quad.
  defp ipv6_string(pieces) do
    case longest_zero_run(pieces) do
      {start, length} when length >= 2 ->
        hex_pieces(Enum.take(pieces, start)) <>
          "::" <> hex_pieces(Enum.drop(pieces, start + length))

      _shorter ->
        hex_pieces(pieces)
    end
  end

  defp hex_pieces(pieces),
    do: Enum.map_join(pieces, ":", &(&1 |> Integer.to_string(16) |> String.downcase()))

  # `Enum.max_by/3` keeps the first of equal runs.
  defp longest_zero_run(pieces) do
    pieces
    |> Enum.with_index()
    |> Enum.chunk_by(fn {piece, _i} -> piece == 0 end)
    |> Enum.filter(&match?([{0, _i} | _rest], &1))
    |> Enum.max_by(&length/1, fn -> [] end)
    |> case do
      [{0, start} | _rest] = run -> {start, length(run)}
      [] -> {0, 0}
    end
  end

  defp partition_errors(value, path) when is_map(value) do
    value
    |> Shape.check_into(partition_spec(), path, [])
    |> partition_bounds(value, path)
  end

  defp partition_errors(_value, path), do: [{path, "must be an object"}]

  defp partition_spec, do: {:object, %{"index" => positive(), "count" => positive()}}

  defp partition_bounds(errors, %{"index" => index, "count" => count}, path)
       when is_integer(index) and index >= 1 and is_integer(count) and count >= 1 do
    if index <= count and count <= @max_partitions,
      do: errors,
      else: [{path, "is invalid"} | errors]
  end

  defp partition_bounds(errors, _value, _path), do: errors
end
