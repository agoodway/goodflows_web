defmodule GoodFlowsWeb.Api.V1.OrchestratorDecisionOperations do
  @moduledoc """
  What the question and merge approval controllers share: the plug that
  refuses a write to a change request that is not `draft` or `open` before
  its body is read, and the OpenAPI responses of their routes.
  """
  import Plug.Conn

  alias GoodFlows.OrchestratorDecisions
  alias GoodFlowsWeb.FallbackController

  alias GoodFlowsWeb.Schemas.{ErrorResponse, ValidationErrorResponse}

  @doc "Function plug: `409` unless the loaded change request is `draft` or `open`."
  @spec require_active(Plug.Conn.t(), term()) :: Plug.Conn.t()
  def require_active(conn, _opts) do
    case OrchestratorDecisions.require_active(conn.assigns.change_request) do
      :ok -> conn
      error -> conn |> FallbackController.call(error) |> halt()
    end
  end

  @doc "The error responses of a read."
  @spec read_errors() :: keyword()
  def read_errors do
    [
      unauthorized: {"Missing, expired or revoked API key", "application/json", ErrorResponse},
      forbidden: {"Public or cache keys", "application/json", ErrorResponse},
      not_found: {"No such project or change request", "application/json", ErrorResponse},
      not_acceptable: {"`Accept` does not allow JSON", "application/json", ErrorResponse},
      unprocessable_entity:
        {"Invalid project slug or number", "application/json", ValidationErrorResponse}
    ]
  end

  @doc "The error responses of a write, its own ones (`403`, `409`) aside."
  @spec write_errors() :: keyword()
  def write_errors do
    Keyword.merge(read_errors(),
      bad_request: {"Malformed JSON or unreadable body", "application/json", ErrorResponse},
      request_timeout: {"Body was not received in time", "application/json", ErrorResponse},
      request_entity_too_large: {"Body exceeds 64 KiB", "application/json", ErrorResponse},
      unsupported_media_type:
        {"Not `application/json`, or a `Content-Encoding` other than `identity`",
         "application/json", ErrorResponse},
      unprocessable_entity:
        {"Invalid body, or invalid project slug or number", "application/json",
         ValidationErrorResponse}
    )
  end
end
