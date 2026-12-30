defmodule GoodFlowsWeb.Plugs.DeploymentStart do
  @moduledoc """
  Authenticates a deployment start and loads its project, for
  `POST /api/v1/projects/:project/deployments` only (the router's
  `:deployment_start` pipeline).

  It runs the plugs of every other project write, in the same order, and
  stops at the first that halts: `GoodFlowsWeb.Plugs.ApiAuth`, its
  `:require_write_access` check, `GoodFlowsWeb.Plugs.RequireParsedBody`,
  `GoodFlowsWeb.Plugs.LoadProject` and
  `GoodFlowsWeb.Plugs.RefuseArchivedProject`.

  When a database call of theirs fails, the request halts with the `503`
  that `GoodFlows.Deployments.start/3` leads to, so a caller retries
  whichever database call of the request failed. That takes an
  `external_id` in the body and a failure that
  `GoodFlows.StorageErrors.transient_error?/1` recognizes. Every other
  exception is re-raised unchanged: a start without an `external_id` is not
  safe to repeat.

  This is the one case where a body is read before the key is known to be
  valid. It happens only after such a failure, within the limits of
  `GoodFlowsWeb.Plugs.JsonBody`, and the request is halted or raises either
  way.
  """
  @behaviour Plug

  import Plug.Conn, only: [halt: 1]

  alias GoodFlows.StorageErrors
  alias GoodFlowsWeb.FallbackController

  alias GoodFlowsWeb.Plugs.{
    ApiAuth,
    JsonBody,
    LoadProject,
    RefuseArchivedProject,
    RequireParsedBody
  }

  @body_opts [limit: :change_request_max_body_bytes, default: 65_536]

  @impl Plug
  def init(_opts) do
    for {plug, opts} <- [
          {ApiAuth, []},
          {ApiAuth, :require_write_access},
          {RequireParsedBody, []},
          {LoadProject, []},
          {RefuseArchivedProject, []}
        ],
        do: {plug, plug.init(opts)}
  end

  @impl Plug
  def call(conn, plugs) do
    Plug.run(conn, plugs)
  rescue
    error in [DBConnection.ConnectionError, Postgrex.Error] ->
      with true <- StorageErrors.transient_error?(error),
           {:ok, conn} <- JsonBody.read(conn, @body_opts),
           %{"external_id" => external_id} when not is_nil(external_id) <- conn.private.json_body do
        conn
        |> FallbackController.call({:error, :deployment_storage_unavailable})
        |> halt()
      else
        _not_repeatable -> reraise error, __STACKTRACE__
      end
  end
end
