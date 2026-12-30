defmodule GoodFlowsWeb.Plugs.RefuseArchivedProject do
  @moduledoc """
  Refuses a write to an archived project with `409` and error code
  `project_archived`. `GET`, `HEAD` and `OPTIONS` requests pass.

  Runs after `GoodFlowsWeb.Plugs.LoadProject` and after the request's key,
  role and cache scope checks, so a key that may not write at all still
  gets `403`, and before any lookup of a resource under the project or any
  check of the body. It reads the project `LoadProject` assigned, so it
  makes no database call of its own.

  Archive, unarchive, deleting the project, deleting a cache key, deleting
  a webhook and rotating a webhook secret are routed around it. Routes whose
  role or cache scope check runs in the controller call `check/1` there,
  after that check.
  """
  @behaviour Plug

  import Plug.Conn, only: [halt: 1]

  alias GoodFlows.Projects.Project
  alias GoodFlowsWeb.FallbackController

  @reads ~w(GET HEAD OPTIONS)

  # The project writes an archived project accepts, as OpenAPI paths.
  @accepted_writes [
    {:post, "/api/v1/projects/{project}/archive"},
    {:post, "/api/v1/projects/{project}/unarchive"},
    {:delete, "/api/v1/projects/{project}"},
    {:delete, "/api/v1/projects/{project}/cache-keys/{id}"},
    {:delete, "/api/v1/projects/{project}/webhooks/{id}"},
    {:post, "/api/v1/projects/{project}/webhooks/{id}/rotate_secret"}
  ]

  @doc "The `{method, OpenAPI path}` of each project write an archived project accepts."
  @spec accepted_writes() :: [{atom(), String.t()}]
  def accepted_writes, do: @accepted_writes

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(%Plug.Conn{method: method} = conn, _opts) when method in @reads, do: conn

  def call(conn, _opts) do
    case check(conn) do
      :ok -> conn
      error -> conn |> FallbackController.call(error) |> halt()
    end
  end

  @doc "`:ok`, or `{:error, {:project_archived, slug}}` when the loaded project is archived."
  @spec check(Plug.Conn.t()) :: :ok | {:error, {:project_archived, String.t()}}
  def check(%Plug.Conn{assigns: %{project: %Project{} = project}}) do
    if Project.archived?(project), do: {:error, {:project_archived, project.slug}}, else: :ok
  end
end
