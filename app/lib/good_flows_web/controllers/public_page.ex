defmodule GoodFlowsWeb.PublicPage do
  @moduledoc """
  Shared public representation. Build explicit projections once, then use
  the same fields and absolute links for HTML, Markdown, JSON and Atom.
  """
  alias GoodFlowsWeb.Endpoint

  @metadata ~w(slug name description homepage_url repository_url install_command)a

  @doc "Account index, including accounts without public projects."
  def account(account, projects) do
    root = root(account)

    rows =
      for {project, latest} <- projects do
        p = metadata(root, project)
        Map.put(p, :latest_release, if(latest.version, do: summary(p.url, latest)))
      end

    build(:account, account, nil, root, %{account: %{slug: account}, projects: rows})
  end

  @doc "Project highlight and recent releases."
  def project(account, project, releases) do
    p = metadata(root(account), project)

    data =
      Map.merge(p, %{
        account: %{slug: account},
        releases_url: p.url <> "/releases",
        atom_url: p.url <> "/releases.atom",
        latest_release: if(releases != [], do: detail(p.url, hd(releases))),
        recent_releases: Enum.map(releases, &summary(p.url, &1))
      })

    build(:project, account, project.slug, p.url, data)
  end

  @doc "A release page and its navigable next cursor. Only validated paging parameters are carried forward."
  def releases(account, project, {rows, next}, params) do
    url = root(account) <> "/" <> project.slug
    query = Map.take(params, ~w(limit cursor))
    base = url <> "/releases"
    page = build(:releases, account, project.slug, base, Enum.map(rows, &summary(url, &1)), query)
    next_url = if next, do: with_query(base, Map.put(query, "cursor", next))
    Map.merge(page, %{next_cursor: next, next_url: next_url})
  end

  @doc "Canonical release detail, including direct responses to latest."
  def release(account, project, release) do
    data = detail(root(account) <> "/" <> project.slug, release)
    build(:release, account, project.slug, data.url, data)
  end

  @doc "Feed metadata and entries with public file URLs."
  def feed(account, project, releases) do
    url = root(account) <> "/" <> project.slug

    updated =
      case releases do
        [] -> project.updated_at
        [latest | _] -> latest.published_at
      end

    %{
      account: account,
      title: project.name || project.slug,
      updated: updated,
      url: url <> "/releases",
      entries: Enum.map(releases, &detail(url, &1))
    }
  end

  @doc "The exact JSON envelope."
  def json(%{data: data, next_cursor: next}), do: %{data: data, next_cursor: next}
  def json(%{data: data}), do: %{data: data}

  defp root(account), do: Endpoint.url() <> "/p/" <> account

  defp metadata(root, project),
    do: project |> Map.take(@metadata) |> Map.put(:url, root <> "/" <> project.slug)

  defp summary(url, r), do: Map.put(common(url, r), :file_count, r.file_count)

  defp common(url, r),
    do: %{
      version: r.version,
      commit: r.commit,
      published_at: r.published_at,
      url: url <> "/releases/" <> version_path(r.version)
    }

  defp version_path("latest"), do: "by-version/latest"
  defp version_path(version), do: version

  defp detail(url, r) do
    data = common(url, r)

    files =
      for f <- r.files do
        %{
          name: f.name,
          size: f.size,
          sha256: f.sha256,
          content_type: f.content_type,
          download_url: data.url <> "/files/" <> f.name
        }
      end

    Map.merge(data, %{notes: r.notes, files: files})
  end

  defp build(type, account, project, base, data, query \\ %{}) do
    root = root(account)
    project_url = if project, do: root <> "/" <> project
    md = with_query(base, Map.put(query, "format", "md"))
    json = with_query(base, Map.put(query, "format", "json"))
    links = [{"Markdown", "text/markdown", md}, {"JSON", "application/json", json}]

    links =
      if project,
        do: links ++ [{"Atom", "application/atom+xml", project_url <> "/releases.atom"}],
        else: links

    %{
      type: type,
      account: account,
      project: project,
      account_url: root,
      project_url: project_url,
      canonical_url: with_query(base, query),
      json_url: json,
      links: links,
      data: data
    }
  end

  defp with_query(url, params) when map_size(params) == 0, do: url
  defp with_query(url, params), do: url <> "?" <> URI.encode_query(params)
end
