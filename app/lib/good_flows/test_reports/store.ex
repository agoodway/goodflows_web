defmodule GoodFlows.TestReports.Store do
  @moduledoc """
  The `GoodFlows.Repo` calls that store test reports and their summaries,
  behind one thin module so tests can stub storage failures (with Mimic)
  without copying `GoodFlows.Repo` for the whole suite.
  """

  alias GoodFlows.Repo

  @doc """
  The result of `fun`, which runs up to two statements in one transaction.
  Postgres cancels each after `limit_ms`, because the timeout of the
  connection covers the transaction as a whole.
  """
  @spec transaction((-> result), pos_integer()) :: result when result: term()
  def transaction(fun, limit_ms) do
    {:ok, result} =
      Repo.transaction(
        fn ->
          Repo.query!("SELECT set_config('statement_timeout', $1, true)", ["#{limit_ms}"],
            log: false
          )

          fun.()
        end,
        timeout: 2 * limit_ms
      )

    result
  end

  @doc "`Repo.insert_all/3`."
  @spec insert_all(module(), [map()], keyword()) :: {non_neg_integer(), nil | [term()]}
  def insert_all(schema, rows, opts), do: Repo.insert_all(schema, rows, opts)

  @doc "`Repo.one/2`."
  @spec one(Ecto.Queryable.t(), keyword()) :: term()
  def one(query, opts), do: Repo.one(query, opts)
end
