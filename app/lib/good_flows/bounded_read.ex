defmodule GoodFlows.BoundedRead do
  @moduledoc """
  Runs one heavy read statement for the API and MCP, with a limit on its time
  and on how many run at once.

  Postgres itself cancels the statement after the read's limit, also while it
  waits for a lock, so the read cannot hold a `GoodFlows.Repo` connection for
  longer. `GoodFlows.Admission` keeps the slots of each kind of read under the
  name of its module, which needs a child in `GoodFlows.Application`, and a
  read over a cap is refused without waiting.

  The caller passes a function that runs the statement, so that its SQL stays a
  literal at the `Repo.query!` call, where Sobelow can check it. Everything that
  limits the read is set here: the transaction with its `statement_timeout`,
  `work_mem` and `jit`, and the options the function must hand to `Repo.query!`.
  Those are the connection's timeout and `log: false`, because the results can
  hold test names and file paths.
  """

  alias GoodFlows.Admission
  alias GoodFlows.Repo
  alias GoodFlows.StorageErrors
  alias GoodFlows.TestReports.StorageError

  @timeout_ms 15_000

  # How much longer than the statement the connection may be held, for a
  # database that does not even answer the cancellation.
  @connection_grace_ms 1_000

  @typedoc """
  Options of `one_row/4`:

    * `:caps` – the most reads of this kind at once
    * `:timeout_ms` – the limit of the statement, from `timeout_ms/1`
    * `:label` – prefix of the error log, see `GoodFlows.StorageErrors`
    * `:work_mem` – the statement's `work_mem`, when the default is too low
    * `:jit` – `"off"` for a statement that takes longer to compile than to run
  """
  @type opts :: [
          caps: Admission.caps(),
          timeout_ms: pos_integer(),
          label: String.t(),
          work_mem: String.t(),
          jit: String.t()
        ]

  @typedoc """
  Runs the statement with the `Repo.query!` options it is given. Write it as a
  capture, `&Repo.query!(@sql, params, &1)`: without the `&1` it does not
  compile, so the options cannot be left out by accident.
  """
  @type statement :: (query_opts :: keyword() -> Postgrex.Result.t())

  @doc """
  How long a read may take, in milliseconds: 15,000, or less when
  `config :good_flows, key` is lower. Config never raises it.
  """
  @spec timeout_ms(atom()) :: pos_integer()
  def timeout_ms(key), do: min(Application.get_env(:good_flows, key, @timeout_ms), @timeout_ms)

  @doc """
  The one row that `statement` reads, in a slot of `kind` on behalf of
  `account_id`. `statement` is called once, inside the read's transaction, and
  only when there is a slot.

  Errors: `:full` when too many reads of the kind are running, and
  `:unavailable` when the database did not answer in time or failed
  transiently. Any other database error raises
  `GoodFlows.TestReports.StorageError`, which quotes no data.
  """
  @spec one_row(atom(), Ecto.UUID.t(), statement(), opts()) ::
          {:ok, [term()]} | {:error, :full | :unavailable}
  def one_row(kind, account_id, statement, opts) when is_function(statement, 1) do
    case Admission.acquire(kind, account_id, opts[:caps]) do
      {:ok, slot} ->
        try do
          query(statement, opts)
        after
          Admission.release(kind, slot)
        end

      :full ->
        {:error, :full}
    end
  end

  defp query(statement, opts) do
    StorageErrors.persist(fn -> run(statement, opts) end,
      unavailable: :unavailable,
      project_fkey: "test_reports_project_id_fkey",
      storage_error: StorageError,
      label: opts[:label]
    )
  end

  defp run(statement, opts) do
    timeout = opts[:timeout_ms] + @connection_grace_ms

    Repo.transaction(
      fn ->
        set_local("statement_timeout", "#{opts[:timeout_ms]}")
        if opts[:work_mem], do: set_local("work_mem", opts[:work_mem])
        if opts[:jit], do: set_local("jit", opts[:jit])
        %{rows: [row]} = statement.(log: false, timeout: timeout)
        row
      end,
      timeout: timeout
    )
  end

  defp set_local(setting, value),
    do: Repo.query!("SELECT set_config($1, $2, true)", [setting, value], log: false)
end
