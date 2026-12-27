defmodule GoodFlowsWeb.DeploymentStartRetry do
  @moduledoc """
  Answers a deployment start whose key or project lookup failed with the
  `503` that `GoodFlows.Deployments.start/3` leads to, so a caller retries
  whichever database call of the request failed.

  Only `POST /api/v1/projects/:project/deployments` with an `external_id` in
  its body gets it, and only for a failure that
  `GoodFlows.StorageErrors.transient_error?/1` recognizes. Every other
  exception is re-raised unchanged: a start without an `external_id` is not
  safe to repeat.

  This is the one case where a body is read before the key is known to be
  valid. It happens only after such a failure on that route, within the
  limits of `GoodFlowsWeb.Plugs.JsonBody`, and the request is halted or
  raises either way.
  """

  import Plug.Conn, only: [halt: 1]

  alias GoodFlows.StorageErrors
  alias GoodFlowsWeb.FallbackController
  alias GoodFlowsWeb.Plugs.JsonBody

  @body_opts [limit: :change_request_max_body_bytes, default: 65_536]

  @doc "Runs `fun`, a plug's database lookup, and returns its conn or the halted `503`."
  @spec guard(Plug.Conn.t(), (-> Plug.Conn.t())) :: Plug.Conn.t()
  def guard(conn, fun) do
    fun.()
  rescue
    error in [DBConnection.ConnectionError, Postgrex.Error] ->
      with true <- StorageErrors.transient_error?(error),
           {:ok, conn} <- read_start(conn),
           %{"external_id" => external_id} when not is_nil(external_id) <- conn.private.json_body do
        conn
        |> FallbackController.call({:error, :deployment_storage_unavailable})
        |> halt()
      else
        _not_repeatable -> reraise error, __STACKTRACE__
      end
  end

  defp read_start(
         %Plug.Conn{
           method: "POST",
           path_info: ["api", "v1", "projects", _project, "deployments"]
         } = conn
       ),
       do: JsonBody.read(conn, @body_opts)

  defp read_start(_conn), do: :error
end
