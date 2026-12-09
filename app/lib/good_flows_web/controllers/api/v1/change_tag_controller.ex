defmodule GoodFlowsWeb.Api.V1.ChangeTagController do
  @moduledoc """
  Tags of a project under `/api/v1/projects/:project/tags`. Any `sk_` key
  of the account creates, renames, recolors and deletes (project write
  pipeline); `sk_` and `pk_` keys list (project read pipeline). `ck_` keys
  are `403`. A tag is named in the path by its name, percent-encoded and
  matched ignoring case. Create and edit bodies are strict JSON read after
  the project is resolved. See `GoodFlows.ChangeTags`.
  """
  use GoodFlowsWeb, :controller
  use OpenApiSpex.ControllerSpecs

  alias GoodFlows.ChangeTags
  alias GoodFlowsWeb.ApiParams
  alias GoodFlowsWeb.Plugs.JsonBody

  alias GoodFlowsWeb.Schemas.{
    ChangeTagConflictResponse,
    ChangeTagCreateRequest,
    ChangeTagLimitResponse,
    ChangeTagListResponse,
    ChangeTagResponse,
    ChangeTagUpdateRequest,
    ErrorResponse,
    ValidationErrorResponse
  }

  plug JsonBody,
       [limit: :change_request_max_body_bytes, default: 65_536] when action in [:create, :update]

  action_fallback GoodFlowsWeb.FallbackController

  tags(["Tags"])

  @unauthorized {"Missing, expired or revoked API key", "application/json", ErrorResponse}
  @not_acceptable {"`Accept` does not allow JSON", "application/json", ErrorResponse}
  @write_forbidden {"Public or cache keys", "application/json", ErrorResponse}
  @body_errors [
    bad_request: {"Malformed JSON or unreadable body", "application/json", ErrorResponse},
    request_timeout: {"Body was not received in time", "application/json", ErrorResponse},
    request_entity_too_large: {"Body exceeds 64 KiB", "application/json", ErrorResponse},
    unsupported_media_type:
      {"Not `application/json`, or a `Content-Encoding` other than `identity`",
       "application/json", ErrorResponse}
  ]
  @name [
    name: [
      in: :path,
      type: :string,
      description: "The tag's name, percent-encoded (`needs%20review`), matched ignoring case",
      required: true
    ]
  ]

  operation(:index,
    summary: "List tags",
    description:
      "Every tag of the project with its `name` and `color`, ordered by name ignoring case.",
    parameters: ApiParams.project(),
    responses: [
      ok: {"The tags", "application/json", ChangeTagListResponse},
      unauthorized: @unauthorized,
      forbidden: {"Cache keys", "application/json", ErrorResponse},
      not_found: {"No such project in this account", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      unprocessable_entity: {"Invalid project slug", "application/json", ValidationErrorResponse}
    ]
  )

  @doc "Lists the project's tags."
  def index(conn, _params), do: render(conn, :index, tags: ChangeTags.list(conn.assigns.project))

  operation(:create,
    summary: "Create a tag",
    description: """
    Creates a tag of the project with `name` and `color` (`gray` when not sent) and answers
    `201` with them. `name` is 1 to 50 characters after trimming, stored trimmed, with no
    control characters, no commas, and not made only of `.` characters; `color` is one of
    `gray`, `red`, `orange`, `yellow`, `green`, `teal`, `blue`, `purple` and `pink`. Any
    other body is `422` on the field at fault. A name another tag of the project has,
    ignoring case, is `409` `tag_exists` with that tag's `name` and `color`, creating
    nothing, so a retried create is harmless. A project holds at most 500 tags; one more is
    `422` `tag_limit`. Decided in this order: `403`, `422` on the body, `tag_exists`, then
    `tag_limit`.
    """,
    parameters: ApiParams.project(),
    request_body: {"Name and color", "application/json", ChangeTagCreateRequest, required: true},
    responses:
      [
        created: {"The new tag", "application/json", ChangeTagResponse},
        unauthorized: @unauthorized,
        forbidden: @write_forbidden,
        not_found: {"No such project in this account", "application/json", ErrorResponse},
        not_acceptable: @not_acceptable,
        conflict: {"`tag_exists`", "application/json", ChangeTagConflictResponse},
        unprocessable_entity:
          {"Invalid name, color, body or project slug, or `tag_limit`", "application/json",
           ChangeTagLimitResponse}
      ] ++ @body_errors
  )

  @doc "Creates a tag."
  def create(conn, _params) do
    %{project: project, current_api_key: api_key} = conn.assigns

    with {:ok, tag} <- ChangeTags.create(project, api_key, conn.private.json_body) do
      conn
      |> put_status(:created)
      |> render(:show, tag: tag)
    end
  end

  operation(:update,
    summary: "Rename or recolor a tag",
    description: """
    Sets one or both of `name` and `color` of the tag, under the rules of creation, and
    answers `200` with its `name` and `color`. Every change linked to the tag reads the new
    name and color at once. An edit that changes nothing answers `200` and records nothing.
    A new name another tag of the project has, ignoring case, is `409` `tag_exists`, changing
    nothing; changing only the case of the tag's own name is allowed. Decided in this order:
    `403`, `404` for a name the project has no tag for, `422` on the body, then `tag_exists`.
    """,
    parameters: ApiParams.project() ++ @name,
    request_body:
      {"New name, color or both", "application/json", ChangeTagUpdateRequest, required: true},
    responses:
      [
        ok: {"The tag after the edit", "application/json", ChangeTagResponse},
        unauthorized: @unauthorized,
        forbidden: @write_forbidden,
        not_found:
          {"No such project in this account, or no such tag in this project", "application/json",
           ErrorResponse},
        not_acceptable: @not_acceptable,
        conflict: {"`tag_exists`", "application/json", ChangeTagConflictResponse},
        unprocessable_entity:
          {"Invalid name, color, body or project slug", "application/json",
           ValidationErrorResponse}
      ] ++ @body_errors
  )

  @doc "Renames or recolors a tag."
  def update(conn, %{"name" => name}) do
    %{project: project, current_api_key: api_key} = conn.assigns

    with {:ok, tag} <- ChangeTags.update(project, api_key, name, conn.private.json_body) do
      render(conn, :show, tag: tag)
    end
  end

  operation(:delete,
    summary: "Delete a tag",
    description:
      "Removes the tag from every change linked to it and deletes it. A name the project has " <>
        "no tag for is `404`.",
    parameters: ApiParams.project() ++ @name,
    responses: [
      no_content: "Deleted",
      unauthorized: @unauthorized,
      forbidden: @write_forbidden,
      not_found:
        {"No such project in this account, or no such tag in this project", "application/json",
         ErrorResponse},
      not_acceptable: @not_acceptable,
      unprocessable_entity: {"Invalid project slug", "application/json", ValidationErrorResponse}
    ]
  )

  @doc "Deletes a tag."
  def delete(conn, %{"name" => name}) do
    %{project: project, current_api_key: api_key} = conn.assigns

    with :ok <- ChangeTags.delete(project, api_key, name) do
      send_resp(conn, :no_content, "")
    end
  end
end
