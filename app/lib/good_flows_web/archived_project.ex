defmodule GoodFlowsWeb.ArchivedProject do
  @moduledoc """
  Read-only dashboard pages for an archived project.

  `guard/2` runs in the mount of every project page, after it assigned
  `:project`. It assigns `:project_archived?`, which the page reads to hide
  its write controls, and attaches a `handle_event` hook that refuses the
  page's write events while the project is archived: the hook reads the
  project row again, so a page opened before the project was archived is
  refused too, with a flash, and changes nothing. The page itself does not
  update when the project is archived elsewhere.

  The banner is rendered by the dashboard layout from the page's `:project`
  (`GoodFlowsWeb.Layouts.project_archived_banner/1`).
  """
  import Phoenix.Component, only: [assign: 3]
  import Phoenix.LiveView, only: [attach_hook: 4, put_flash: 3]

  alias GoodFlows.Projects
  alias GoodFlows.Projects.Project

  @doc """
  Assigns `:project_archived?` and refuses `write_events` while the
  socket's `:project` is archived. `on_refuse` is applied to the socket of
  each refused event, for a page that must undo state the event would
  have ended.
  """
  @spec guard(
          Phoenix.LiveView.Socket.t(),
          [String.t()],
          (Phoenix.LiveView.Socket.t() -> Phoenix.LiveView.Socket.t())
        ) :: Phoenix.LiveView.Socket.t()
  def guard(socket, write_events, on_refuse \\ & &1)

  def guard(%{assigns: %{project: %Project{} = project}} = socket, write_events, on_refuse) do
    socket
    |> assign(:project_archived?, Project.archived?(project))
    |> attach_hook(:refuse_archived_writes, :handle_event, fn event, _params, socket ->
      if event in write_events and Projects.archived_id?(socket.assigns.project.id),
        do: {:halt, socket |> refuse() |> on_refuse.()},
        else: {:cont, socket}
    end)
  end

  # A page that found no project redirects; it has nothing to guard.
  def guard(socket, _write_events, _on_refuse), do: assign(socket, :project_archived?, false)

  @doc "Puts the flash of a refused write to the socket's archived `:project`."
  @spec refuse(Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  def refuse(%{assigns: %{project: project}} = socket),
    do: put_flash(socket, :error, message(project))

  @doc "Why a write to the archived `project` was refused, and what to do."
  @spec message(Project.t()) :: String.t()
  def message(%Project{slug: slug}) do
    "#{slug} is archived, so it takes no changes. Ask an owner or admin to unarchive it " <>
      "from the Archived view of the Projects page."
  end
end
