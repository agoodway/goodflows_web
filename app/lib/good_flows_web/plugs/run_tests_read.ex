defmodule GoodFlowsWeb.Plugs.RunTestsRead do
  @moduledoc """
  Authenticates a read of a run's tests and loads its project, for
  `GET /api/v1/projects/:project/workflow-runs/:run_id/tests` only (the
  router's `:run_tests_read` pipeline).

  It runs `GoodFlowsWeb.Plugs.ApiAuth`, refuses every key but a private one
  (test names describe private code) and runs
  `GoodFlowsWeb.Plugs.LoadProject`, and stops at the first that halts. Its
  `403` and `404` say what to send instead. When the database cannot answer
  one of them, the request halts with the same retryable `503` as when it
  cannot answer the read itself.
  """
  @behaviour Plug

  import Plug.Conn, only: [halt: 1, put_status: 2]
  import Phoenix.Controller, only: [json: 2]

  alias GoodFlows.Accounts.ApiKey
  alias GoodFlows.StorageErrors
  alias GoodFlowsWeb.FallbackController
  alias GoodFlowsWeb.Plugs.{ApiAuth, LoadProject}

  @impl Plug
  def init(_opts) do
    [
      # Lets cache keys in too, so that they get the `403` below.
      {ApiAuth, ApiAuth.init(:allow_cache_keys)},
      &__MODULE__.require_private_key/1,
      {LoadProject, LoadProject.init(not_found_detail: &__MODULE__.unknown_project/1)}
    ]
  end

  @impl Plug
  def call(conn, plugs) do
    Plug.run(conn, plugs)
  rescue
    error in [DBConnection.ConnectionError, Postgrex.Error] ->
      if StorageErrors.transient_error?(error),
        do: conn |> FallbackController.call({:error, :run_tests_unavailable}) |> halt(),
        else: reraise(error, __STACKTRACE__)
  end

  @doc "Halts with `403` unless the authenticated key is a private one."
  @spec require_private_key(Plug.Conn.t()) :: Plug.Conn.t()
  def require_private_key(conn) do
    if ApiKey.can_write?(conn.assigns.current_api_key) do
      conn
    else
      conn
      |> put_status(:forbidden)
      |> json(%{
        errors: %{
          detail: "This API key may not read tests; send a private key, which starts with sk_"
        }
      })
      |> halt()
    end
  end

  @doc "The `detail` of the `404` for a project `slug` the account does not have."
  @spec unknown_project(String.t()) :: String.t()
  def unknown_project(slug) do
    "The account has no project with the slug #{slug}; list its projects with GET /api/v1/projects"
  end
end
