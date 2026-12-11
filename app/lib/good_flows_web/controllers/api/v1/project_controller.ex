defmodule GoodFlowsWeb.Api.V1.ProjectController do
  @moduledoc """
  Create, list, show, update, and delete the account's projects. Reads
  accept any API key; writes require a private (`sk_`) key of an account
  owner or admin. `PATCH` updates settings but never renames a project.
  """
  use GoodFlowsWeb, :controller
  use OpenApiSpex.ControllerSpecs

  alias GoodFlows.Accounts.AccountUser
  alias GoodFlows.Projects
  alias GoodFlows.Projects.Project
  alias GoodFlowsWeb.ApiParams

  alias GoodFlowsWeb.Schemas.{
    ConflictResponse,
    ErrorResponse,
    ProjectListResponse,
    ProjectRequest,
    ProjectResponse,
    ProjectUpdateRequest,
    ValidationErrorResponse
  }

  action_fallback GoodFlowsWeb.FallbackController

  plug :require_admin when action in [:create, :update, :delete]

  tags(["Projects"])

  @project_param ApiParams.project()
  @editable_keys Enum.map(Project.editable_fields(), &Atom.to_string/1)

  operation(:index,
    summary: "List projects",
    description: "The account's projects, ordered by `slug`.",
    responses: [
      ok: {"The account's projects", "application/json", ProjectListResponse},
      unauthorized: {"Missing or invalid API key", "application/json", ErrorResponse}
    ]
  )

  @doc "Lists the account's projects ordered by slug."
  def index(conn, _params) do
    render(conn, :index, projects: Projects.list_projects(conn.assigns.current_account))
  end

  operation(:create,
    summary: "Create a project",
    request_body: {"Project", "application/json", ProjectRequest, required: true},
    responses: [
      unsupported_media_type: ApiParams.unsupported_media_type(),
      created: {"The created project", "application/json", ProjectResponse},
      unauthorized: {"Missing or invalid API key", "application/json", ErrorResponse},
      forbidden:
        {"Public keys and plain members cannot write", "application/json", ErrorResponse},
      unprocessable_entity:
        {"Invalid or duplicate slug, default branch, visibility or metadata", "application/json",
         ValidationErrorResponse}
    ]
  )

  @doc "Creates a project."
  def create(conn, _params) do
    attrs = Map.take(conn.body_params, ["slug" | @editable_keys])

    with {:ok, project} <- Projects.create_project(conn.assigns.current_account, attrs) do
      conn
      |> put_status(:created)
      |> render(:show, project: project)
    end
  end

  operation(:show,
    summary: "Get a project",
    parameters: @project_param,
    responses: [
      ok: {"The project", "application/json", ProjectResponse},
      unauthorized: {"Missing or invalid API key", "application/json", ErrorResponse},
      not_found: {"No such project in this account", "application/json", ErrorResponse},
      unprocessable_entity: {"Invalid project slug", "application/json", ValidationErrorResponse}
    ]
  )

  @doc "Shows the project loaded by `GoodFlowsWeb.Plugs.LoadProject`."
  def show(conn, _params) do
    render(conn, :show, project: conn.assigns.project)
  end

  operation(:update,
    summary: "Update project settings",
    description: """
    An owner or admin with a private key can change `default_branch`,
    `visibility`, `name`, `description`, `homepage_url`, `repository_url`
    and `install_command`. Omitted fields are unchanged. Use `null` to
    clear optional metadata. Other keys, including `slug`, return `422`.
    Changing `default_branch` changes only which scope later cache lookups
    fall back to. It moves or deletes no cache entry.
    """,
    parameters: @project_param,
    request_body: {"Project update", "application/json", ProjectUpdateRequest, required: true},
    responses: [
      ok: {"The updated project", "application/json", ProjectResponse},
      unsupported_media_type: ApiParams.unsupported_media_type(),
      unauthorized: {"Missing or invalid API key", "application/json", ErrorResponse},
      forbidden:
        {"Public keys and plain members cannot write", "application/json", ErrorResponse},
      not_found: {"No such project in this account", "application/json", ErrorResponse},
      unprocessable_entity:
        {"Invalid setting, unknown key, or invalid project slug", "application/json",
         ValidationErrorResponse}
    ]
  )

  @doc "Updates project settings; unknown keys return `422`."
  def update(conn, _params) do
    body = conn.body_params

    case Map.keys(body) -- @editable_keys do
      [] ->
        with {:ok, project} <-
               Projects.update_project(conn.assigns.current_account, conn.assigns.project, body) do
          render(conn, :show, project: project)
        end

      unknown ->
        conn
        |> put_status(:unprocessable_entity)
        |> json(%{errors: Map.new(unknown, &{&1, ["is not allowed"]})})
    end
  end

  operation(:delete,
    summary: "Delete a project",
    description:
      "Only a project without recipes, test reports, workflow runs, change requests " <>
        "(in any state), verification runs (in any status), stored changes, releases (in " <>
        "any status) or deployments can be deleted; " <>
        "otherwise `409`. " <>
        "Cache entries, cache keys, review policy versions and feature index versions are " <>
        "deleted with the project.",
    parameters: @project_param,
    responses: [
      no_content: "Deleted",
      unauthorized: {"Missing or invalid API key", "application/json", ErrorResponse},
      forbidden:
        {"Public keys and plain members cannot write", "application/json", ErrorResponse},
      not_found: {"No such project in this account", "application/json", ErrorResponse},
      conflict:
        {"The project still has recipes, test reports, workflow runs, change requests, " <>
           "verification runs, stored changes, releases or deployments", "application/json",
         ConflictResponse},
      unprocessable_entity: {"Invalid project slug", "application/json", ValidationErrorResponse}
    ]
  )

  @doc "Deletes a project that has no recipes or test reports."
  def delete(conn, _params) do
    with :ok <- Projects.delete_project(conn.assigns.current_account, conn.assigns.project) do
      send_resp(conn, :no_content, "")
    end
  end

  # Creating or deleting a project reshapes the whole account, so plain
  # members, like in the dashboard, may only read.
  defp require_admin(conn, _opts) do
    if AccountUser.admin?(conn.assigns.current_account_user) do
      conn
    else
      conn |> GoodFlowsWeb.FallbackController.call({:error, :forbidden}) |> halt()
    end
  end
end
