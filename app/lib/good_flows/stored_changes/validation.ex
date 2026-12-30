defmodule GoodFlows.StoredChanges.Validation do
  @moduledoc """
  Validates a stored change's files with `GoodFlows.StoredChanges.Validator`
  against a project's specs snapshot, and shapes the result a version
  stores as its `validation`:

      %{"valid" => boolean, "errors" => [%{"path", "message"}],
        "warnings" => [...], "errors_total" => n, "warnings_total" => n,
        "specs_commit" => commit | nil, "validated_at" => ISO 8601}

  At most 200 errors and 200 warnings are kept, in 0.15.0's order;
  the totals count them all.

  `run/3` reads the snapshot current when it starts (or the one given as
  `:snapshot`) and every dependency it reaches, then validates outside any
  lock in a task under `GoodFlows.StoredChanges.ValidationSupervisor`.
  At most `:stored_change_validation_slots` validations (default: the
  number of schedulers) run at once, and at most half of them, and at
  least 1, for the project's account (`GoodFlows.StoredChanges.ValidationSlots`):
  one that cannot start because its account holds that many waits for a
  slot like one that finds every slot taken, and is returned as
  `:unfinished` at once when its account already has that many waiting,
  whatever it holds.
  A validation that has not finished within
  `:stored_change_validation_timeout_ms` (default 5,000) of being asked
  for, waiting for a slot included, or that crashes, is logged and
  returned as `:unfinished`. `unfinished/1` is the result a push stores
  then.
  """
  import Ecto.Query

  require Logger

  alias GoodFlows.FrontMatter
  alias GoodFlows.Projects.Project
  alias GoodFlows.Repo
  alias GoodFlows.SpecsSnapshots.Snapshot
  alias GoodFlows.StoredChanges.{Change, Push, ValidationSlots, Validator, Version}

  @max_listed 200
  @default_timeout_ms 5_000
  @unfinished "Validation could not finish within its time limit or failed; push again or " <>
                "retry later, and tell the server's operator if it keeps happening"

  @typedoc "A stored validation result, with string keys as stored."
  @type result :: %{String.t() => term()}

  @typedoc """
  What `run/3` validates: the change id, its files and declared artifact
  paths, and optionally `depends_on` as already read from `change.md`, and
  `untyped` true for a version stored without its type being read.
  """
  @type change :: %{
          required(:change_id) => String.t(),
          required(:files) => %{String.t() => String.t()},
          required(:artifact_paths) => [String.t()],
          optional(:depends_on) => [String.t()] | nil,
          optional(:untyped) => boolean()
        }

  @doc """
  Validates `change` in `project`. Returns `{:ok, result, snapshot}` with
  the snapshot used (nil when the project has none), or `{:unfinished,
  snapshot}`. Option `:snapshot` validates against that snapshot instead
  of the current one.
  """
  @spec run(Project.t(), change(), keyword()) ::
          {:ok, result(), Snapshot.t() | nil} | {:unfinished, Snapshot.t() | nil}
  def run(%Project{} = project, change, opts \\ []) do
    snapshot = Keyword.get_lazy(opts, :snapshot, fn -> current_snapshot(project.id) end)

    input = %{
      id: change.change_id,
      files: change.files,
      artifacts: change.artifact_paths,
      untyped: Map.get(change, :untyped, false),
      specs: snapshot && snapshot.files,
      dependencies: dependencies(project.id, change, snapshot),
      active: active(project.id, change, snapshot)
    }

    case run_budgeted(project.account_id, input) do
      {:ok, report} -> {:ok, result(report, snapshot), snapshot}
      :unfinished -> {:unfinished, snapshot}
    end
  end

  @doc "The result stored for a version whose validation could not finish."
  @spec unfinished(Snapshot.t() | nil) :: result()
  def unfinished(snapshot) do
    result(%{errors: [{nil, @unfinished}], warnings: []}, snapshot)
  end

  @doc "The project's current snapshot, or nil."
  @spec current_snapshot(Ecto.UUID.t()) :: Snapshot.t() | nil
  def current_snapshot(project_id),
    do: Repo.one(from s in Snapshot, where: s.project_id == ^project_id and s.current)

  defp result(%{errors: errors, warnings: warnings}, snapshot) do
    %{
      "valid" => errors == [],
      "errors" => listed(errors),
      "warnings" => listed(warnings),
      "errors_total" => length(errors),
      "warnings_total" => length(warnings),
      "specs_commit" => snapshot && snapshot.commit,
      "validated_at" => DateTime.to_iso8601(DateTime.utc_now())
    }
  end

  defp listed(problems) do
    problems
    |> Enum.take(@max_listed)
    |> Enum.map(fn {path, message} -> %{"path" => path, "message" => message} end)
  end

  defp run_budgeted(account_id, input) do
    validator = Application.get_env(:good_flows, :stored_change_validator, Validator)

    timeout =
      Application.get_env(:good_flows, :stored_change_validation_timeout_ms, @default_timeout_ms)

    task =
      Task.Supervisor.async_nolink(GoodFlows.StoredChanges.ValidationSupervisor, fn ->
        with :ok <- ValidationSlots.acquire(account_id),
             do: {:checked, validator.check(input)}
      end)

    case Task.yield(task, timeout) || Task.shutdown(task, :brutal_kill) do
      {:ok, {:checked, report}} ->
        {:ok, report}

      {:ok, :busy} ->
        Logger.error(
          "stored change validation of #{input.id} could not start: its account already has " <>
            "#{ValidationSlots.account_limit()} validations waiting for a slot"
        )

        :unfinished

      {:exit, reason} ->
        Logger.error(
          "stored change validation of #{input.id} failed: #{Exception.format_exit(reason)}"
        )

        :unfinished

      nil ->
        Logger.error("stored change validation of #{input.id} took longer than #{timeout} ms")
        :unfinished
    end
  end

  # Every id the change depends on, directly or through a dependency whose
  # deltas are applied, as `GoodFlows.StoredChanges.Validator` takes it.
  defp dependencies(project_id, change, snapshot) do
    direct =
      case Map.fetch(change, :depends_on) do
        {:ok, ids} when is_list(ids) -> ids
        _other -> direct_dependencies(change.files["change.md"])
      end

    reach(project_id, change.change_id, direct, snapshot, %{})
  end

  defp direct_dependencies(text) when is_binary(text) do
    case FrontMatter.parse(text) do
      {:ok, %{"depends_on" => list}} when is_list(list) ->
        Enum.filter(list, &Push.change_id?/1)

      _other ->
        []
    end
  end

  defp direct_dependencies(_text), do: []

  defp reach(_project_id, _self, [], _snapshot, found), do: found

  defp reach(project_id, self, ids, snapshot, found) do
    ids = ids |> Enum.uniq() |> Enum.reject(&(&1 == self or Map.has_key?(found, &1)))

    stored =
      Repo.all(
        from c in Change,
          left_join: v in Version,
          on: v.stored_change_id == c.id and v.version == c.latest_version,
          where: c.project_id == ^project_id and c.change_id in ^ids,
          select: {c.change_id, c.state, v}
      )
      |> Map.new(fn {id, state, version} -> {id, {state, version}} end)

    archived = MapSet.new((snapshot && snapshot.archived) || [])

    resolved =
      Map.new(ids, fn id ->
        {id, resolve(Map.get(stored, id), MapSet.member?(archived, id), snapshot)}
      end)

    next =
      for {_id, {:apply, depends_on, _files}} <- resolved, dep <- depends_on, do: dep

    reach(project_id, self, next, snapshot, Map.merge(found, resolved))
  end

  # The spec deltas of the project's other active stored changes (not
  # abandoned, latest version not archived), read only when the change has
  # a delta whose missing targets the validator may name an adder for.
  defp active(project_id, change, snapshot) do
    if snapshot != nil and Enum.any?(Map.keys(change.files), &String.starts_with?(&1, "specs/")) do
      Repo.all(
        from c in Change,
          join: v in Version,
          on: v.stored_change_id == c.id and v.version == c.latest_version,
          where:
            c.project_id == ^project_id and c.change_id != ^change.change_id and
              c.state != "abandoned" and not v.archived,
          select:
            {c.change_id,
             fragment(
               "(SELECT COALESCE(jsonb_object_agg(f.key, f.value), '{}'::jsonb) FROM jsonb_each(?) f WHERE starts_with(f.key, 'specs/'))",
               v.files
             )}
      )
      |> Map.new()
    else
      %{}
    end
  end

  defp resolve(nil, true, _snapshot), do: :in_snapshot
  defp resolve(nil, false, _snapshot), do: :unknown
  defp resolve({"abandoned", _version}, _archived?, _snapshot), do: :abandoned
  defp resolve({_state, nil}, _archived?, _snapshot), do: :no_version

  defp resolve({_state, %Version{} = version}, _archived?, snapshot) do
    if version.archived and snapshot != nil and
         DateTime.before?(version.inserted_at, snapshot.inserted_at),
       do: :in_snapshot,
       else: {:apply, version.depends_on || [], version.files}
  end
end
