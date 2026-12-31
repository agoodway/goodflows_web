defmodule GoodFlows.ReviewPolicies.Document do
  @moduledoc """
  The `review-policy/1` document: its version 0 default, the effective
  document with defaults filled in, the settings active in this server
  version, and the validator for write bodies.

  A policy has `format` `review-policy/1` and the optional sections
  `scenarios`, `evidence`, `claims`, `paths`, `size`, `coverage`, `merge`,
  `review`, `code_review` and `orchestrator`, each with fixed optional keys
  (design D5). An omitted section or key takes its version 0 value in
  `effective/1`, except `orchestrator.user_id`, which has none and stays left
  out: released CLIs cannot print a null there. `paths` is replaced as a
  whole. Verdicts apply `builtin_paths/0` after `paths` unless `paths`
  lists the same glob. An unknown section or key, or a null, is an error
  on that key. The stored document is kept as given.

  The version 0 default needs no linked change, workflows, scenario sets
  or feature index: Git facts and a `change-claims/2` file can make a
  change request mergeable. Only the scenario settings read the linked
  change (an intent set needs a `change_id`, and `spec_gaps` reads the
  intent set's coverage), and version 0 turns them off with
  `require_approved_intent` false and `spec_gaps` `ignore`. A project that
  links changes opts in by writing a version that turns them on.

  `evidence.required_jobs` is opt-in and absent from the default. When
  set, it names every workflow in `evidence.required_workflows` (and no
  other) with the nonempty, distinct job names that must pass in it; a
  workflow with a floor is judged by the strict evidence rule
  (`GoodFlows.ChangeRequests.Evidence`).

  `active_settings/0` lists the dotted settings that take effect in this
  server version. Later phases add their settings to that one list; a
  setting missing from it never changes a verdict.
  """

  alias GoodFlows.ReviewPolicies.Glob
  alias GoodFlows.TestReports.Shape
  alias GoodFlows.WorkflowRuns.Validator, as: RunValidator

  @format "review-policy/1"
  @outcomes ~w(needs_review blocked ignore)
  @review_outcomes ~w(needs_review ignore)
  @diff_only_outcomes ~w(needs_review weakening ignore)
  @carry_modes ~w(identical_diff unchanged_items)
  @failed_outcomes ~w(ignore needs_review blocked)
  @max_failed 1..10
  @approvers ~w(any other_member admin)
  @approve_limits ~w(none small_two_way two_way any)
  @merge_limits ~w(none two_way any)
  @answer_limits ~w(none ordinary any)
  @proof_levels ~w(stated pointed walked ran)
  @max_required_workflows 32
  @max_required_jobs 64
  @max_globs 100
  @max_note_bytes 1_024
  @lease_ttl ~r/\A([1-9][0-9]{0,6})([smh])\z/
  @min_lease_seconds 60
  @max_lease_seconds 3_600

  @default %{
    "format" => @format,
    "scenarios" => %{
      "require_approved_intent" => false,
      "should_failures" => "needs_review",
      "spec_gaps" => "ignore",
      "approver" => "any",
      "diff_only" => "needs_review"
    },
    "evidence" => %{"required_workflows" => [], "ignore_paths" => ["docs/**", "**/*.md"]},
    "claims" => %{
      "one_way_door" => "needs_review",
      "min_proof_level" => "ran",
      "open_items" => "needs_review"
    },
    "paths" => [],
    "size" => %{"max_changed_files" => 40, "max_changed_lines" => 1500},
    "coverage" => %{
      "unmapped_areas" => "ignore",
      "undriven_features" => "ignore",
      "ignore_paths" =>
        ~w(**/*.md **/*.txt **/*.toml **/*.yaml **/*.yml **/*.ini **/*.cfg **/*.conf goodflows/changes/**)
    },
    "merge" => %{"lease_ttl" => "10m", "regrade_merge_result" => true},
    "review" => %{"carry" => "identical_diff"},
    "code_review" => %{
      "required" => false,
      "failed_outcome" => "ignore",
      "max_failed" => 3,
      "cover_head" => false
    },
    "orchestrator" => %{
      "approve_changes" => "two_way",
      "merge" => "two_way",
      "answer_questions" => "ordinary",
      "answer_reviews" => "ordinary"
    }
  }

  @active_settings ~w(
    scenarios.require_approved_intent
    scenarios.should_failures
    scenarios.spec_gaps
    scenarios.approver
    scenarios.diff_only
    evidence.required_workflows
    evidence.required_jobs
    evidence.ignore_paths
    claims.one_way_door
    claims.min_proof_level
    claims.open_items
    paths
    size.max_changed_files
    size.max_changed_lines
    coverage.unmapped_areas
    coverage.undriven_features
    coverage.ignore_paths
    merge.lease_ttl
    merge.regrade_merge_result
    review.carry
    code_review.required
    code_review.failed_outcome
    code_review.max_failed
    code_review.cover_head
    orchestrator.user_id
    orchestrator.approve_changes
    orchestrator.merge
    orchestrator.answer_questions
    orchestrator.answer_reviews
  )

  @builtin_ignore_paths ["goodflows/specs/**/*.md", "goodflows/changes/**/*.md"]
  @builtin_paths [%{"glob" => "goodflows.toml", "outcome" => "needs_review"}]

  @typedoc "A validated write body."
  @type write :: %{previous_version: non_neg_integer(), policy: map(), note: String.t() | nil}

  @doc "The only accepted `format`."
  @spec format() :: String.t()
  def format, do: @format

  @doc "The version 0 document, used by a project that never wrote one."
  @spec default() :: map()
  def default, do: @default

  @doc "The dotted setting names that take effect in this server version."
  @spec active_settings() :: [String.t()]
  def active_settings, do: @active_settings

  @doc """
  The globs every project's verdict ignores on top of
  `evidence.ignore_paths`: the Markdown files of goodflows changes and
  durable specs. They are not part of any policy or effective document, a
  policy cannot remove them, and they do not count toward its glob limit.
  """
  @spec builtin_ignore_paths() :: [String.t()]
  def builtin_ignore_paths, do: @builtin_ignore_paths

  @doc """
  The `paths` entries every project's verdict applies after its policy's
  `paths`: the repository's root `goodflows.toml`, which holds the CI jobs
  and settings verdicts depend on, needs review. A policy `paths` entry
  with exactly the same glob replaces the built-in entry, whatever its
  outcome, `ignore` included; any other glob adds to it. They are not part
  of any policy or effective document and do not count toward its glob
  limit.
  """
  @spec builtin_paths() :: [map()]
  def builtin_paths, do: @builtin_paths

  @doc "Proof levels, lowest first."
  @spec proof_levels() :: [String.t()]
  def proof_levels, do: @proof_levels

  @doc """
  The effective document: `policy` with every omitted section and key
  filled from the version 0 default. `paths` is taken whole when given.
  """
  @spec effective(map()) :: map()
  def effective(policy) when is_map(policy) do
    Map.new(@default, fn
      {"format", value} -> {"format", value}
      {"paths", value} -> {"paths", Map.get(policy, "paths", value)}
      {section, defaults} -> {section, Map.merge(defaults, Map.get(policy, section, %{}))}
    end)
  end

  @doc """
  Validates a normalized write body: `previous_version`, `policy` and an
  optional `note`, and no other key. Errors are `{path, message}` pairs.
  """
  @spec validate_write(term()) :: {:ok, write()} | {:error, [GoodFlows.JsonDocument.error()]}
  def validate_write(body) do
    spec =
      {:object,
       %{
         "previous_version" => {:int, 0},
         "policy" => policy_spec(),
         "note" => {:omit, {:string, min: 1, max: @max_note_bytes}}
       }}

    case Shape.check(body, spec, []) ++ required_jobs_coverage(body) do
      [] ->
        {:ok,
         %{
           previous_version: body["previous_version"],
           policy: body["policy"],
           note: Map.get(body, "note")
         }}

      errors ->
        {:error, errors}
    end
  end

  defp policy_spec do
    {:object,
     %{
       "format" => {:enum, [@format]},
       "scenarios" =>
         section(%{
           "require_approved_intent" => :boolean,
           "should_failures" => {:enum, @review_outcomes},
           "spec_gaps" => {:enum, @review_outcomes},
           "approver" => {:enum, @approvers},
           "diff_only" => {:enum, @diff_only_outcomes}
         }),
       "evidence" =>
         section(%{
           "required_workflows" => {:fun, &required_workflows_errors/2, :required_workflows},
           "required_jobs" => {:fun, &required_jobs_errors/2, :required_jobs},
           "ignore_paths" => {:list, glob_spec(), max: @max_globs}
         }),
       "claims" =>
         section(%{
           "one_way_door" => {:enum, @outcomes},
           "min_proof_level" => {:enum, @proof_levels},
           "open_items" => {:enum, @outcomes}
         }),
       "paths" => {:omit, {:fun, &paths_errors/2, :paths}},
       "size" => section(%{"max_changed_files" => {:int, 1}, "max_changed_lines" => {:int, 1}}),
       "coverage" =>
         section(%{
           "unmapped_areas" => {:enum, @outcomes},
           "undriven_features" => {:enum, @outcomes},
           "ignore_paths" => {:list, glob_spec(), max: @max_globs}
         }),
       "merge" =>
         section(%{
           "lease_ttl" => {:fun, &lease_ttl_errors/2, :lease_ttl},
           "regrade_merge_result" => :boolean
         }),
       "review" =>
         {:omit, {:object, %{"carry" => {:optional, one_of(@carry_modes, :review_carry)}}}},
       "code_review" =>
         {:omit,
          {:object,
           %{
             "required" => {:optional, :boolean},
             "failed_outcome" => {:optional, one_of(@failed_outcomes, :failed_outcome)},
             "max_failed" => {:optional, {:fun, &max_failed_errors/2, :max_failed}},
             "cover_head" => {:optional, :boolean}
           }}},
       "orchestrator" =>
         {:omit,
          {:object,
           %{
             "user_id" => {:optional, {:fun, &user_id_errors/2, :user_id}},
             "approve_changes" => {:optional, one_of(@approve_limits, :approve_changes)},
             "merge" => {:optional, one_of(@merge_limits, :merge)},
             "answer_questions" => {:optional, one_of(@answer_limits, :answer_questions)},
             "answer_reviews" => {:optional, one_of(@answer_limits, :answer_reviews)}
           }}}
     }}
  end

  # A null is refused here too, with the same message, so the error names
  # the allowed values.
  defp one_of(values, kind) do
    {first, [last]} = Enum.split(values, -1)
    message = "must be #{Enum.join(first, ", ")} or #{last}"
    {:fun, fn value, path -> if value in values, do: [], else: [{path, message}] end, kind}
  end

  defp max_failed_errors(value, path) do
    if is_integer(value) and value in @max_failed,
      do: [],
      else: [{path, "must be an integer from #{@max_failed.first} to #{@max_failed.last}"}]
  end

  # Whether the id names a plain member is checked where the version is
  # stored (`GoodFlows.ReviewPolicies.write/4`).
  defp user_id_errors(value, path) do
    if is_binary(value) and byte_size(value) == 36 and Ecto.UUID.cast(value) != :error,
      do: [],
      else: [{path, "must be the user id (a UUID) of a member; leave it out for no orchestrator"}]
  end

  defp section(fields), do: {:omit, {:object, Map.new(fields, fn {k, v} -> {k, {:omit, v}} end)}}

  defp glob_spec, do: {:fun, &glob_errors/2, :glob}

  defp glob_errors(value, path) do
    case Glob.error(value) do
      nil -> []
      message -> [{path, message}]
    end
  end

  # Names follow the workflow-run name rule.
  defp required_workflows_errors(value, path) when is_list(value) do
    cond do
      length(value) > @max_required_workflows ->
        [{path, "must not have more than #{@max_required_workflows} entries"}]

      not Enum.all?(value, &RunValidator.valid_name?/1) ->
        [{path, "must hold workflow names"}]

      not distinct?(value) ->
        [{path, "must not repeat a workflow"}]

      true ->
        []
    end
  end

  defp required_workflows_errors(_value, path), do: [{path, "must be an array"}]

  # `evidence.required_jobs` maps each required workflow to the jobs that
  # must pass in it: nonempty, distinct names, at most
  # #{@max_required_jobs} per workflow.
  defp required_jobs_errors(value, path) when is_map(value) do
    Enum.flat_map(Enum.sort(value), fn {workflow, jobs} ->
      at = path ++ [workflow]

      cond do
        not RunValidator.valid_name?(workflow) ->
          [{path, "must be keyed by workflow names"}]

        not is_list(jobs) ->
          [{at, "must be an array"}]

        jobs == [] ->
          [{at, "must not be empty"}]

        length(jobs) > @max_required_jobs ->
          [{at, "must not have more than #{@max_required_jobs} entries"}]

        not Enum.all?(jobs, &RunValidator.valid_name?/1) ->
          [{at, "must hold job names"}]

        not distinct?(jobs) ->
          [{at, "must not repeat a job"}]

        true ->
          []
      end
    end)
  end

  defp required_jobs_errors(_value, path), do: [{path, "must be an object"}]

  # With `required_jobs`, its keys are exactly `required_workflows`.
  defp required_jobs_coverage(%{
         "policy" => %{"evidence" => %{"required_jobs" => jobs} = evidence}
       })
       when is_map(jobs) do
    workflows = Map.get(evidence, "required_workflows", [])

    if is_list(workflows) and Enum.sort(Map.keys(jobs)) == Enum.sort(Enum.uniq(workflows)),
      do: [],
      else: [
        {["policy", "evidence", "required_jobs"],
         "must name exactly the workflows in required_workflows"}
      ]
  end

  defp required_jobs_coverage(_body), do: []

  defp paths_errors(value, path) do
    entry = {:object, %{"glob" => glob_spec(), "outcome" => {:enum, @outcomes}}}

    case Shape.check_into(value, {:list, entry, max: @max_globs}, path, []) do
      [] ->
        if distinct?(Enum.map(value, & &1["glob"])),
          do: [],
          else: [{path, "must not repeat a glob"}]

      errors ->
        errors
    end
  end

  defp lease_ttl_errors(value, path) when is_binary(value) do
    with [_all, n, unit] <- Regex.run(@lease_ttl, value),
         seconds when seconds in @min_lease_seconds..@max_lease_seconds <-
           String.to_integer(n) * unit_seconds(unit) do
      []
    else
      _other -> [{path, "must be a duration from 1m to 1h such as 90s, 10m or 1h"}]
    end
  end

  defp lease_ttl_errors(_value, path), do: [{path, "must be a string"}]

  @doc """
  The seconds of a valid `merge.lease_ttl` (`<n>s`, `<n>m` or `<n>h`), such
  as 600 for the default `10m`.
  """
  @spec lease_ttl_seconds(String.t()) :: pos_integer()
  def lease_ttl_seconds(value) do
    [_all, n, unit] = Regex.run(@lease_ttl, value)
    String.to_integer(n) * unit_seconds(unit)
  end

  defp unit_seconds("s"), do: 1
  defp unit_seconds("m"), do: 60
  defp unit_seconds("h"), do: 3_600

  defp distinct?(list), do: length(Enum.uniq(list)) == length(list)
end
