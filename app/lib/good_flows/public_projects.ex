defmodule GoodFlows.PublicProjects do
  @moduledoc """
  Read-only public projects of active accounts. All release lookups start from
  the same published scope, including the lateral lookup on the account page.
  """
  import Ecto.Query

  alias GoodFlows.Accounts.Account
  alias GoodFlows.Caches
  alias GoodFlows.Caches.ObjectStore
  alias GoodFlows.KeysetCursor
  alias GoodFlows.Projects.Project
  alias GoodFlows.Releases.{Release, ReleaseFile}
  alias GoodFlows.Repo

  @doc "Lists projects with at most one release each, or nil for an unavailable account."
  def account(slug) do
    if Account.valid_slug?(slug) do
      id =
        Repo.one(from a in Account, where: a.slug == ^slug and a.status == :active, select: a.id)

      if id, do: projects(id)
    end
  end

  defp projects(account_id) do
    latest =
      from r in published(),
        where: r.project_id == parent_as(:project).id,
        select: map(r, [:version, :commit, :published_at, :file_count]),
        limit: 1

    Repo.all(
      from p in Project,
        as: :project,
        where: p.account_id == ^account_id and p.visibility == :public and is_nil(p.archived_at),
        left_lateral_join: r in subquery(latest),
        on: true,
        order_by: p.slug,
        select: {p, r}
    )
  end

  @doc "Returns a public, unarchived project under an active account, or nil."
  def project(account, slug) do
    if Account.valid_slug?(account) and Project.valid_slug?(slug) do
      Repo.one(
        from p in Project,
          join: a in assoc(p, :account),
          where:
            a.slug == ^account and a.status == :active and p.slug == ^slug and
              p.visibility == :public and is_nil(p.archived_at)
      )
    end
  end

  defp published do
    from r in Release,
      where: r.status == "published",
      order_by: [desc: r.published_at, desc: r.id]
  end

  defp published(%Project{id: id}), do: where(published(), [r], r.project_id == ^id)
  defp files, do: from(f in ReleaseFile, order_by: f.name)

  @doc "The five most recent releases, with files loaded for the highlight only."
  def recent(project) do
    case Repo.all(limit(published(project), 5)) do
      [] -> []
      [latest | rest] -> [Repo.preload(latest, files: files()) | rest]
    end
  end

  @doc "The feed and all its enclosures in two queries."
  def feed(project) do
    project |> published() |> limit(50) |> Repo.all() |> Repo.preload(files: files())
  end

  @doc "Checks the public list parameters independently of account or project lookup."
  def page_params(params) do
    {%{limit: 50, cursor: nil}, %{limit: :integer, cursor: :string}}
    |> Ecto.Changeset.cast(params, [:limit, :cursor], empty_values: [])
    |> Ecto.Changeset.validate_number(:limit,
      greater_than_or_equal_to: 1,
      less_than_or_equal_to: 200
    )
    |> KeysetCursor.put_cursor(&KeysetCursor.decode_time_id/1)
    |> Ecto.Changeset.apply_action(:list)
  end

  @doc "A page of summaries and a cursor for the last returned row if more follow."
  def page(project, %{limit: limit, cursor: cursor}) do
    {rows, more} =
      project
      |> published()
      |> KeysetCursor.before(:published_at, cursor)
      |> select([r], map(r, [:id, :version, :commit, :published_at, :file_count]))
      |> limit(^(limit + 1))
      |> Repo.all()
      |> Enum.split(limit)

    next =
      if more != [] do
        last = List.last(rows)
        KeysetCursor.encode_time_id(last.published_at, last.id)
      end

    {rows, next}
  end

  @doc "Published release by version or the reserved :latest selector, with sorted files."
  def release(project, version) do
    project |> selected(version) |> Repo.one() |> Repo.preload(files: files())
  end

  defp selected(project, :latest), do: limit(published(project), 1)

  defp selected(project, version) do
    if valid_segment?(version),
      do: where(published(project), [r], r.version == ^version),
      else: where(published(project), false)
  end

  defp valid_segment?(s), do: String.valid?(s) and not String.contains?(s, <<0>>)

  @doc "Selects the release before filtering its files, so latest never falls back to an older file."
  def file(project, version, name) do
    if valid_segment?(name) do
      release = select(selected(project, version), [r], r.id)

      Repo.one(
        from f in ReleaseFile, where: f.release_id in subquery(release) and f.name == ^name
      )
    end
  end

  @doc "Signs a download for immediate redirection. Never expose signer errors or URLs in logs."
  def sign(%ReleaseFile{} = file) do
    opts = %{
      expires_in: Caches.setting(:cache_download_url_ttl_seconds),
      query: [{"response-content-disposition", ~s(attachment; filename="#{file.name}")}]
    }

    {:ok, ObjectStore.presign_get(file.object_key, opts)}
  rescue
    _ -> :unavailable
  end
end
