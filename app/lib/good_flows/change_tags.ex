defmodule GoodFlows.ChangeTags do
  @moduledoc """
  Tags of a project (the `change-tags` capability): each has a `name`,
  unique in the project ignoring case, and a `color` from
  `GoodFlows.ChangeTags.Tag.colors/0`. Stored changes link to tags through
  `stored_change_tags`, so a rename or recolor reaches every linked change
  at once, and deleting a tag removes it from every change.

  Every write runs in one transaction under the project's tag lock
  (`lock_tags/1`, an advisory lock), so the 500-tag limit and the unique
  name hold under concurrency, and each write that changes something
  records its `tag_created`, `tag_updated` or `tag_deleted` event in the
  same transaction. A write to a project deleted meanwhile is
  `:not_found`.

  A name is 1 to 50 characters after trimming, stored trimmed, with no
  control characters, no commas, and not made only of `.` characters,
  which clients and proxies would remove from a tag route's path.
  """
  import Ecto.Query

  alias GoodFlows.Accounts.ApiKey
  alias GoodFlows.ChangeTags.Tag
  alias GoodFlows.DocumentErrors
  alias GoodFlows.ProjectEvents
  alias GoodFlows.Projects.Project
  alias GoodFlows.Repo
  alias GoodFlows.Review
  alias GoodFlows.TestReports.Shape

  @max_tags 500
  @max_name_chars 50
  @control ~r/[\x{0000}-\x{001F}\x{007F}-\x{009F}]/u

  @typedoc "The errors of a tag create or edit."
  @type write_error ::
          :not_found
          | {:not_found, String.t()}
          | :tag_limit
          | {:tag_exists, Tag.t()}
          | {:invalid_body, DocumentErrors.errors()}

  @doc "The most tags a project may hold."
  @spec max_tags() :: pos_integer()
  def max_tags, do: @max_tags

  @doc "Every tag of the project, ordered by name ignoring case."
  @spec list(Project.t()) :: [Tag.t()]
  def list(%Project{id: project_id}) do
    Repo.all(
      from t in Tag,
        where: t.project_id == ^project_id,
        order_by: [fragment("lower(?)", t.name), t.name]
    )
  end

  @doc "How many stored changes carry the tag."
  @spec change_count(Tag.t()) :: non_neg_integer()
  def change_count(%Tag{id: id}) do
    Repo.one(
      from l in "stored_change_tags",
        where: l.tag_id == type(^id, :binary_id),
        select: count()
    )
  end

  @doc """
  Creates a tag from a body of `name` and an optional `color` (`gray` when
  not sent) and no other key. Decided in this order: `{:invalid_body,
  errors}`, `{:tag_exists, tag}` naming the tag that has the name ignoring
  case, then `:tag_limit` when the project already holds #{@max_tags} tags.
  """
  @spec create(Project.t(), ApiKey.t() | Review.actor(), term()) ::
          {:ok, Tag.t()} | {:error, write_error()}
  def create(%Project{} = project, by, body) do
    spec = {:object, %{"name" => {:fun, &name_shape/2, :tag_name}, "color" => color_spec()}}

    with {:ok, attrs} <- params(body, spec) do
      Repo.transaction(fn -> create_locked(project, attrs, Review.actor(by)) end)
    end
  end

  defp create_locked(project, attrs, actor) do
    lock_tags(project)

    cond do
      existing = by_name(project, attrs.name) ->
        Repo.rollback({:tag_exists, existing})

      count(project) >= @max_tags ->
        Repo.rollback(:tag_limit)

      true ->
        tag =
          Repo.insert!(%Tag{
            project_id: project.id,
            name: attrs.name,
            color: Map.get(attrs, :color, "gray")
          })

        ProjectEvents.record(
          project.id,
          nil,
          "tag_created",
          %{"name" => tag.name, "color" => tag.color},
          actor
        )

        tag
    end
  end

  @doc """
  Renames or recolors the tag named `name` (matched ignoring case) from a
  body of one or both of `name` and `color`, under the rules of creation.
  Decided in this order: `{:not_found, detail}` for a name the project
  has no tag for, `{:invalid_body, errors}`, then
  `{:tag_exists, tag}` when another tag has the new name ignoring case.
  An edit that changes nothing returns the tag unchanged and writes nothing.
  """
  @spec update(Project.t(), ApiKey.t() | Review.actor(), String.t(), term()) ::
          {:ok, Tag.t()} | {:error, write_error()}
  def update(%Project{} = project, by, name, body) when is_binary(name) do
    spec =
      {:object, %{"name" => {:omit, {:fun, &name_shape/2, :tag_name}}, "color" => color_spec()}}

    with %Tag{} <- by_name(project, name) || {:error, no_tag(name)},
         {:ok, attrs} <- params(body, spec),
         :ok <- if(attrs == %{}, do: {:error, empty_body()}, else: :ok) do
      Repo.transaction(fn -> update_locked(project, name, attrs, Review.actor(by)) end)
    end
  end

  defp update_locked(project, name, attrs, actor) do
    lock_tags(project)
    tag = by_name(project, name) || Repo.rollback(no_tag(name))
    other = by_name(project, Map.get(attrs, :name, tag.name))

    if other && other.id != tag.id, do: Repo.rollback({:tag_exists, other})

    changes = Map.reject(attrs, fn {field, value} -> Map.fetch!(tag, field) == value end)

    if changes == %{} do
      tag
    else
      updated = tag |> Ecto.Changeset.change(changes) |> Repo.update!()

      ProjectEvents.record(
        project.id,
        nil,
        "tag_updated",
        %{"from_name" => tag.name, "name" => updated.name, "color" => updated.color},
        actor
      )

      updated
    end
  end

  @doc """
  Deletes the tag named `name` (matched ignoring case), removing it from
  every change linked to it. `{:not_found, detail}` when the project has
  no such tag.
  """
  @spec delete(Project.t(), ApiKey.t() | Review.actor(), String.t()) ::
          :ok | {:error, :not_found | {:not_found, String.t()}}
  def delete(%Project{} = project, by, name) when is_binary(name) do
    Repo.transaction(fn ->
      lock_tags(project)
      tag = by_name(project, name) || Repo.rollback(no_tag(name))
      # The links go with the tag (`ON DELETE CASCADE`), and the changes
      # they leave get no `change_updated`.
      Repo.delete!(tag)

      ProjectEvents.record(
        project.id,
        nil,
        "tag_deleted",
        %{"name" => tag.name},
        Review.actor(by)
      )
    end)
    |> case do
      {:ok, _tag} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp no_tag(name),
    do:
      {:not_found,
       "This project has no tag named #{inspect(name)}; list the project's tags with " <>
         "GET /api/v1/projects/:project/tags to find its name"}

  @doc """
  Takes the project's tag lock for the rest of the transaction, after
  checking the project still exists (rolls back `:not_found` otherwise).
  Every tag create, edit and delete of the project holds it.
  """
  @spec lock_tags(Project.t()) :: :ok
  def lock_tags(%Project{id: project_id}) do
    query = from p in Project, where: p.id == ^project_id, lock: "FOR KEY SHARE", select: p.id
    if Repo.one(query) == nil, do: Repo.rollback(:not_found)

    Repo.query!(
      "SELECT pg_advisory_xact_lock(hashtextextended('project_tags:' || $1, 0))",
      [project_id],
      log: false
    )

    :ok
  end

  defp by_name(%Project{id: project_id}, name) do
    Repo.one(
      from t in Tag,
        where:
          t.project_id == ^project_id and
            fragment("lower(?)", t.name) == fragment("lower(?)", ^name)
    )
  end

  defp count(%Project{id: project_id}),
    do: Repo.aggregate(from(t in Tag, where: t.project_id == ^project_id), :count)

  defp params(body, spec) do
    case Shape.check(body, spec, []) do
      [] ->
        {:ok,
         Map.new(Map.take(body, ["name", "color"]), fn
           {"name", name} -> {:name, String.trim(name)}
           {"color", color} -> {:color, color}
         end)}

      errors ->
        {:error, {:invalid_body, DocumentErrors.render(errors)}}
    end
  end

  defp empty_body,
    do:
      {:invalid_body,
       %{"body" => ["must hold name, color or both; send the new name or color of the tag"]}}

  defp color_spec, do: {:omit, {:fun, &color_shape/2, :tag_color}}

  defp color_shape(color, path) do
    if color in Tag.colors(),
      do: [],
      else: [{path, "must be one of #{Enum.join(Tag.colors(), ", ")}"}]
  end

  defp name_shape(name, path) when is_binary(name) do
    trimmed = String.trim(name)

    cond do
      trimmed == "" ->
        [{path, "can't be blank; give the tag a name"}]

      String.length(trimmed) > @max_name_chars ->
        [{path, "must be at most #{@max_name_chars} characters; shorten the name"}]

      Regex.match?(@control, trimmed) ->
        [{path, "must not contain control characters such as tabs or line breaks"}]

      String.contains?(trimmed, ",") ->
        [{path, "must not contain commas, which separate names in the tag filter"}]

      trimmed =~ ~r/\A\.+\z/ ->
        [{path, "must not be made only of dots, which a URL path cannot carry; add a letter"}]

      true ->
        []
    end
  end

  defp name_shape(_name, path), do: [{path, "must be a string"}]
end
