defmodule GoodFlowsWeb.Api.V1.VersionController do
  @moduledoc """
  Names the server's version, the build it runs and the goodflows CLI
  releases it supports. Public, so a tool can ask even when its key is wrong.
  """
  use GoodFlowsWeb, :controller
  use OpenApiSpex.ControllerSpecs

  alias GoodFlowsWeb.{ApiVersion, MinimumCliVersion}
  alias GoodFlowsWeb.Schemas.VersionResponse

  # RFC 3339 is stricter than DateTime.from_iso8601/1: the offset needs its
  # minutes.
  @rfc3339 ~r/\A\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d+)?(Z|[+-]\d\d:\d\d)\z/

  tags(["Server"])

  operation(:show,
    summary: "Server version and supported CLIs",
    description: """
    Returns the server's version, the build it runs, and the oldest goodflows
    CLI release it supports. Needs no API key, and ignores one that is sent.

    `version` covers the HTTP API under `/api/v1` and not the MCP tools. The
    minor number rises when the API gains something, and the major number when
    the API breaks or `minimum_cli_version` rises.

    `minimum_cli_version` is advice: the server does not refuse an older CLI.

    Later server versions may add fields. Ignore fields you do not recognize.
    The response is never cached (`Cache-Control: no-store`).
    """,
    security: [],
    responses: [ok: {"Server version", "application/json", VersionResponse}]
  )

  @doc "Renders the server version, its build and the minimum CLI version."
  def show(conn, _params) do
    json(conn, %{
      data: %{
        version: ApiVersion.current(),
        commit: commit(System.get_env("GIT_SHA", "")),
        built_at: built_at(System.get_env("BUILT_AT", "")),
        minimum_cli_version: MinimumCliVersion.current()
      }
    })
  end

  defp commit(sha), do: if(sha =~ ~r/\A[0-9a-f]{40}\z/, do: sha)

  defp built_at(time) do
    # RFC 3339 allows a lowercase t and z, and -00:00 for an unknown local
    # offset; DateTime takes neither.
    time = time |> String.upcase() |> String.replace_suffix("-00:00", "Z")

    with true <- time =~ @rfc3339,
         {:ok, utc, _offset} <- DateTime.from_iso8601(time) do
      utc
    else
      _malformed -> nil
    end
  end
end
