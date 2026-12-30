defmodule GoodFlowsWeb.Api.V1.ProjectController do
  @moduledoc """
  Create, list, show, update, archive, unarchive and delete the account's
  projects. Reads accept any API key; writes require a private (`sk_`) key
  of an account owner or admin. `PATCH` updates settings but never renames
  a project, and an archived project refuses it with `409`
  `project_archived` after the role check.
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

  plug :require_admin when action in [:create, :update, :delete, :archive, :unarchive]
  plug GoodFlowsWeb.Plugs.RefuseArchivedProject when action in [:update]

  tags(["Projects"])

  @project_param ApiParams.project()
  @editable_keys Enum.map(Project.editable_fields(), &Atom.to_string/1)

  operation(:index,
    summary: "List projects",
    description:
      "The account's active projects, ordered by `slug`. With `archived=true`, only its " <>
        "archived projects.",
    parameters: [
      archived: [
        in: :query,
        schema: %OpenApiSpex.Schema{type: :string, enum: ["true", "false"], default: "false"},
        description:
          "`true` lists only archived projects; `false` (the default) only active ones. " <>
            "Any other value is `422`.",
        required: false
      ]
    ],
    responses: [
      ok: {"The account's projects", "application/json", ProjectListResponse},
      unauthorized: {"Missing or invalid API key", "application/json", ErrorResponse},
      unprocessable_entity:
        {"`archived` is neither `true` nor `false`", "application/json", ValidationErrorResponse}
    ]
  )

  @doc "Lists the account's active or archived projects ordered by slug."
  def index(conn, params) do
    case Map.fetch(params, "archived") do
      {:ok, value} when value in ["true", "false"] -> list(conn, value == "true")
      :error -> list(conn, false)
      {:ok, _other} -> unprocessable(conn, %{"archived" => ["must be true or false"]})
    end
  end

  defp list(conn, archived?) do
    projects = Projects.list_projects(conn.assigns.current_account, archived: archived?)
    render(conn, :index, projects: projects)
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
        unprocessable(conn, Map.new(unknown, &{&1, ["is not allowed"]}))
    end
  end

  @archive_errors [
    unauthorized: {"Missing or invalid API key", "application/json", ErrorResponse},
    forbidden:
      {"Public keys and plain members cannot archive or unarchive", "application/json",
       ErrorResponse},
    not_found: {"No such project in this account", "application/json", ErrorResponse},
    unprocessable_entity: {"Invalid project slug", "application/json", ValidationErrorResponse}
  ]

  operation(:archive,
    summary: "Archive a project",
    description: """
    An owner or admin with a private key archives the project: it sets
    `archived_at` and `updated_at`. An archived project is left out of
    project lists and refuses every write under it with `409`
    `project_archived`, except unarchive, deleting the project, deleting a
    cache key, deleting a webhook and rotating a webhook secret. Reads keep
    working. Nothing the project holds changes, `visibility` included, and
    no project event is recorded. Archiving an archived project changes
    nothing.
    """,
    parameters: @project_param,
    responses:
      [ok: {"The archived project", "application/json", ProjectResponse}] ++ @archive_errors
  )

  @doc "Archives the project; an archived one is returned unchanged."
  def archive(conn, _params) do
    with {:ok, project} <-
           Projects.archive_project(conn.assigns.current_account, conn.assigns.project) do
      render(conn, :show, project: project)
    end
  end

  operation(:unarchive,
    summary: "Unarchive a project",
    description: """
    An owner or admin with a private key unarchives the project: it sets
    `archived_at` to `null` and `updated_at`, and the project is listed and
    takes writes again, exactly as it was. The verdicts of its `draft` and
    `open` change requests are recomputed. When that recompute can't be
    queued, nothing changes, the project stays archived, and the answer is
    `503` with `retry-after`. Unarchiving an active project changes nothing.
    """,
    parameters: @project_param,
    responses:
      [ok: {"The unarchived project", "application/json", ProjectResponse}] ++
        @archive_errors ++
        [
          service_unavailable: %OpenApiSpex.Response{
            description:
              "The verdict recompute could not be queued; the project is still archived " <>
                "and nothing changed. Retry the unarchive",
            headers: %{
              "retry-after" => %OpenApiSpex.Header{
                description: "Seconds to wait before retrying the unarchive",
                schema: %OpenApiSpex.Schema{type: :string}
              }
            },
            content: %{"application/json" => %OpenApiSpex.MediaType{schema: ErrorResponse}}
          }
        ]
  )

  @doc """
  Unarchives the project; an active one is returned unchanged. When the
  verdict recompute can't be queued it answers `503` and the project stays
  archived.
  """
  def unarchive(conn, _params) do
    project = conn.assigns.project

    case Projects.unarchive_project(conn.assigns.current_account, project) do
      {:ok, project} ->
        render(conn, :show, project: project)

      {:error, {:enqueue_failed, _reason}} ->
        conn
        |> put_status(:service_unavailable)
        |> put_resp_header("retry-after", "1")
        |> json(%{
          errors: %{
            detail:
              "#{project.slug} is still archived: the recompute of its change request " <>
                "verdicts could not be queued, so nothing changed. Retry the unarchive."
          }
        })

      error ->
        error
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

  @doc "Deletes a project that has no blocking content, archived or not."
  def delete(conn, _params) do
    with :ok <- Projects.delete_project(conn.assigns.current_account, conn.assigns.project) do
      send_resp(conn, :no_content, "")
    end
  end

  defp unprocessable(conn, errors),
    do: conn |> put_status(:unprocessable_entity) |> json(%{errors: errors})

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
