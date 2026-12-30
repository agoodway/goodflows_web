defmodule GoodFlowsWeb.Plugs.PrivateRead do
  @moduledoc """
  Authenticates a read that only private keys may make, and loads its project.

  It runs `GoodFlowsWeb.Plugs.ApiAuth`, refuses every key but a private one
  (test names describe private code) and runs
  `GoodFlowsWeb.Plugs.LoadProject`, and stops at the first that halts. Its
  `403` and `404` say what to send instead. When the database cannot answer
  one of them, the request halts with the same retryable `503` as when it
  cannot answer the read itself.

  Options, both required:

    * `:reads` – what the route reads, for the `403`
    * `:unavailable` – the error `GoodFlowsWeb.FallbackController` turns into
      the `503`
  """
  @behaviour Plug

  import Plug.Conn, only: [halt: 1, put_status: 2]
  import Phoenix.Controller, only: [json: 2]

  alias GoodFlows.Accounts.ApiKey
  alias GoodFlows.StorageErrors
  alias GoodFlowsWeb.FallbackController
  alias GoodFlowsWeb.Plugs.{ApiAuth, LoadProject}

  @impl Plug
  def init(opts), do: {Keyword.fetch!(opts, :reads), Keyword.fetch!(opts, :unavailable)}

  @impl Plug
  def call(conn, {reads, unavailable}) do
    Plug.run(conn, [
      # Lets cache keys in too, so that they get the `403` below.
      {ApiAuth, ApiAuth.init(:allow_cache_keys)},
      &require_private_key(&1, reads),
      {LoadProject, LoadProject.init(not_found_detail: &unknown_project/1)}
    ])
  rescue
    error in [DBConnection.ConnectionError, Postgrex.Error] ->
      if StorageErrors.transient_error?(error),
        do: conn |> FallbackController.call({:error, unavailable}) |> halt(),
        else: reraise(error, __STACKTRACE__)
  end

  defp require_private_key(conn, reads) do
    if ApiKey.can_write?(conn.assigns.current_api_key) do
      conn
    else
      detail = "This API key may not read #{reads}; send a private key, which starts with sk_"
      conn |> put_status(:forbidden) |> json(%{errors: %{detail: detail}}) |> halt()
    end
  end

  defp unknown_project(slug) do
    "The account has no project with the slug #{slug}; list its projects with GET /api/v1/projects"
  end
end
