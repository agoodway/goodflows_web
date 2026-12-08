defmodule GoodFlowsWeb.ReleaseFileController do
  @moduledoc """
  Release file downloads from the dashboard: redirects a member of the
  account to a presigned download of one file of a `published` release of
  the project. The URL is presigned per request and never rendered into a
  page or logged. An unknown project, version or file name and a draft
  release are `404`. The router's `:load_account` plug sends non-members
  to `/dashboard` before this runs.
  """
  use GoodFlowsWeb, :controller

  alias GoodFlows.Projects
  alias GoodFlows.Releases

  @doc "Redirects to the file's presigned download URL, or responds 404."
  def show(conn, %{"slug" => slug, "version" => version, "name" => name}) do
    with {:ok, project} <- Projects.get_project(conn.assigns.current_account, slug),
         {:ok, file} <- Releases.get_published_file(project, version, name) do
      redirect(conn, external: Releases.download_url(file))
    else
      _not_downloadable ->
        conn
        |> put_status(:not_found)
        |> put_view(html: GoodFlowsWeb.ErrorHTML)
        |> render(:"404")
    end
  end
end
