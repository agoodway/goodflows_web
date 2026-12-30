defmodule GoodFlowsWeb.ApiVersion do
  @moduledoc """
  The server's version, which follows the HTTP API that the OpenAPI document
  describes under `/api/v1`:

  - an addition to the API, or a lower `GoodFlowsWeb.MinimumCliVersion`,
    raises the minor number and resets the patch number to 0
  - a breaking change to the API, or a higher minimum CLI version, raises the
    major number and resets the other two to 0
  - anything else, MCP tools included, leaves the version as it is

  `mix api.version_check` fails when the API changed and the version did not
  rise. It cannot tell an addition from a breaking change; a reviewer does.
  """

  @version "1.10.0"

  @doc "The server version, `MAJOR.MINOR.PATCH`."
  @spec current() :: String.t()
  def current, do: @version
end
