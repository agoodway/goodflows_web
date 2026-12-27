defmodule GoodFlowsWeb.PublicController do
  @moduledoc "Stateless public pages, Atom feed and file redirects. No session or API-key authentication."
  use GoodFlowsWeb, :controller

  alias GoodFlows.AccountContext
  alias GoodFlows.Caches.ObjectStore
  alias GoodFlows.PublicProjects

  alias GoodFlowsWeb.{
    ClientIP,
    FormerSlug,
    PublicAtom,
    PublicDownloadLimiter,
    PublicFormat,
    PublicMarkdown,
    PublicPage
  }

  plug :prepare

  plug :negotiate
       when action in [:account, :project, :releases, :latest, :legacy_latest, :release]

  defp prepare(conn, _) do
    download = action_name(conn) in [:latest_download, :legacy_download, :download]

    conn
    |> assign(:representation, :plain)
    |> put_resp_header("cache-control", if(download, do: "no-store", else: "no-cache"))
  end

  defp negotiate(conn, _) do
    conn = put_resp_header(conn, "vary", "Accept")
    accept = get_req_header(conn, "accept")

    case PublicFormat.negotiate(conn.query_params["format"], accept) do
      {:ok, format} ->
        assign(conn, :representation, format)

      :invalid_format ->
        format =
          case PublicFormat.negotiate(nil, accept) do
            {:ok, format} -> format
            _ -> :plain
          end

        conn
        |> assign(:representation, format)
        |> error(400, "Invalid format. Use html, md, markdown or json.")
        |> halt()

      :not_acceptable ->
        conn
        |> error(406, "Set Accept to text/html, text/markdown or application/json.")
        |> halt()
    end
  end

  @doc "Public projects of an active account."
  def account(conn, %{"account" => account}) do
    case PublicProjects.account(account) do
      nil -> missing(conn)
      projects -> respond(conn, PublicPage.account(account, projects))
    end
  end

  @doc "Public project with its latest release and recent history."
  def project(conn, %{"account" => account, "project" => slug}) do
    case PublicProjects.project(account, slug) do
      nil ->
        missing(conn)

      project ->
        respond(conn, PublicPage.project(account, project, PublicProjects.recent(project)))
    end
  end

  @doc "Release history. Check paging before resolving even the account."
  def releases(conn, %{"account" => account, "project" => slug}) do
    with {:ok, params} <- PublicProjects.page_params(conn.query_params),
         project when not is_nil(project) <- PublicProjects.project(account, slug) do
      rows = PublicProjects.page(project, params)
      respond(conn, PublicPage.releases(account, project, rows, conn.query_params))
    else
      nil -> missing(conn)
      {:error, changeset} -> invalid_page(conn, changeset)
    end
  end

  @doc "Named release."
  def release(conn, %{"version" => version} = params), do: detail(conn, params, version)

  @doc "Canonical redirect for browsers, direct representation for other clients."
  def latest(conn, params), do: detail(conn, params, :latest)

  @doc "The literal version stored before latest became a selector."
  def legacy_latest(conn, params), do: detail(conn, params, "latest")

  defp detail(conn, %{"account" => account, "project" => slug}, version) do
    with project when not is_nil(project) <- PublicProjects.project(account, slug),
         release when not is_nil(release) <- PublicProjects.release(project, version) do
      page = PublicPage.release(account, project, release)

      case {version, conn.assigns.representation} do
        {:latest, :html} ->
          redirect(conn, to: URI.parse(page.canonical_url).path)

        {:latest, _} ->
          conn |> put_resp_header("content-location", page.canonical_url) |> respond(page)

        _ ->
          respond(conn, page)
      end
    else
      nil -> missing(conn)
    end
  end

  @doc "Atom ignores the requested page representation."
  def feed(conn, %{"account" => account, "project" => slug}) do
    case PublicProjects.project(account, slug) do
      nil ->
        missing(conn)

      project ->
        feed = PublicPage.feed(account, project, PublicProjects.feed(project))

        conn
        |> put_resp_content_type("application/atom+xml")
        |> text(PublicAtom.render(feed))
    end
  end

  @doc "Downloads from the latest published release."
  def latest_download(conn, params), do: download(conn, params, :latest)

  @doc "Downloads from a named published release."
  def download(conn, %{"version" => version} = params), do: download(conn, params, version)

  @doc "Downloads from the literal legacy version, independent of publication order."
  def legacy_download(conn, params), do: download(conn, params, "latest")

  defp download(conn, %{"account" => account, "project" => slug, "name" => name}, version) do
    with :ok <- PublicDownloadLimiter.check(ClientIP.resolve(conn)),
         true <- ObjectStore.configured?(),
         project when not is_nil(project) <- PublicProjects.project(account, slug),
         file when not is_nil(file) <- PublicProjects.file(project, version, name),
         {:ok, location} <- PublicProjects.sign(file) do
      # Phoenix redirect/2 also puts the destination in an HTML response body.
      conn |> put_resp_header("location", location) |> send_resp(302, "")
    else
      {:limited, seconds} ->
        conn
        |> put_resp_header("retry-after", Integer.to_string(seconds))
        |> error(429, "Too many downloads. Retry in #{seconds} seconds.")

      nil ->
        missing(conn)

      _ ->
        error(conn, 503, "Downloads are unavailable. Try again later.")
    end
  end

  defp respond(%{assigns: %{representation: :json}} = conn, page),
    do: json(conn, PublicPage.json(page))

  defp respond(%{assigns: %{representation: :md}} = conn, page),
    do: markdown(conn, 200, PublicMarkdown.render(page))

  defp respond(conn, page) do
    links =
      Enum.map_join(page.links, ", ", fn {_, type, url} ->
        ~s(<#{url}>; rel="alternate"; type="#{type}")
      end)

    conn
    |> put_resp_header("link", links)
    |> put_format("html")
    |> render(:show,
      page: page,
      public_links: page.links,
      page_title: GoodFlowsWeb.PublicHTML.title(page)
    )
  end

  defp markdown(conn, status, body),
    do: conn |> put_resp_content_type("text/markdown") |> send_resp(status, body)

  # A renamed account's old URLs redirect. Checked only once the lookup fails,
  # so requests for a current slug pay nothing for it.
  defp missing(conn) do
    slug = conn.path_params["account"]

    case AccountContext.get_active_account_by_slug(slug) do
      {:ok, account} when account.slug != slug -> FormerSlug.redirect(conn, account, 301)
      _ -> error(conn, 404, "Not found")
    end
  end

  defp invalid_page(conn, changeset) do
    errors =
      Ecto.Changeset.traverse_errors(changeset, fn _, field, _ ->
        case field do
          :limit -> "Use a limit from 1 to 200."
          :cursor -> "Use the cursor from the previous page."
        end
      end)

    message = errors |> Map.values() |> Enum.join(" ")
    error(conn, 422, message, errors)
  end

  defp error(conn, status, message, fields \\ nil) do
    case conn.assigns.representation do
      :json ->
        conn |> put_status(status) |> json(%{errors: fields || %{detail: message}})

      :md ->
        markdown(conn, status, "# #{status}\n\n#{message}\n")

      :html ->
        conn
        |> put_root_layout(false)
        |> put_format("html")
        |> put_status(status)
        |> render(:error, message: message, status: status)

      :plain ->
        conn |> put_status(status) |> text(message)
    end
  end
end
