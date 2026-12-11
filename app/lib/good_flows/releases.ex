defmodule GoodFlows.Releases do
  @moduledoc """
  Releases (the `releases` capability): versioned releases of a project,
  each a `commit`, Markdown `notes` and up to 100 files in object storage.

  `create/4` validates a body and stores a `draft` release with one
  presigned PUT per file (size, content type and SHA-256 signed in, like
  verify run artifacts). A create of a version the project already has
  is a retry when its `commit`, `notes` and files are the same (canonical
  JSON digest): a draft gets fresh upload URLs, a published release
  none. A different body is `:release_conflict`. Creates of one version
  are serialized by a transaction-level advisory lock, so one release
  exists afterwards.

  A draft expires 24 hours after it was created. Publish, show, list and
  download treat an expired draft as absent (delete still deletes it), and
  `GoodFlows.Releases.Sweep` deletes it; a create of its version deletes
  it at once and stores the new body.

  `publish/3` checks every file's object for its declared size and
  SHA-256 and then makes the release `published`, recording a
  `release_published` event in the same transaction. Deleting a release
  deletes its file rows, which queues their objects for deletion (database
  trigger). Presigned URLs are credentials and are never logged.
  """
  import Ecto.Query

  alias GoodFlows.Accounts.ApiKey
  alias GoodFlows.Caches
  alias GoodFlows.Caches.ObjectStore
  alias GoodFlows.DocumentErrors
  alias GoodFlows.JsonDocument
  alias GoodFlows.KeysetCursor
  alias GoodFlows.ProjectEvents
  alias GoodFlows.Projects.Project
  alias GoodFlows.Releases.{Release, ReleaseFile}
  alias GoodFlows.Repo
  alias GoodFlows.Review
  alias GoodFlows.TestReports.Shape

  @name_rule "[A-Za-z0-9][A-Za-z0-9._+-]*"
  @name_format Regex.compile!("\\A#{@name_rule}\\z")
  @commit_format ~r/\A(?:[0-9a-f]{40}|[0-9a-f]{64})\z/
  @sha256_format ~r/\A[0-9a-f]{64}\z/
  @media_type ~r/\A[A-Za-z0-9!#$&^_.+-]+\/[A-Za-z0-9!#$&^_.+-]+\z/
  @max_version_bytes 128
  @max_name_bytes 255
  @max_content_type_bytes 255
  @max_notes_bytes 102_400
  @max_files 100
  @max_file_bytes 5_368_709_120
  @draft_ttl_seconds 86_400
  @default_page_size 50
  @max_page_size 200

  @typedoc "A presigned file upload."
  @type upload :: %{
          name: String.t(),
          upload_url: String.t(),
          upload_headers: ObjectStore.upload_headers(),
          upload_url_expires_at: DateTime.t()
        }

  @typedoc "The result of a create."
  @type created :: %{release: Release.t(), created: boolean(), uploads: [upload()]}

  @doc "The version and file name rule."
  @spec name_rule() :: String.t()
  def name_rule, do: @name_rule

  @doc "The largest file size in bytes."
  @spec max_file_bytes() :: pos_integer()
  def max_file_bytes, do: @max_file_bytes

  @doc "The most files a release may have."
  @spec max_files() :: pos_integer()
  def max_files, do: @max_files

  @doc """
  Stores a draft release from a normalized JSON body. Errors:
  `{:invalid_body, errors}`, `{:object_store_unconfigured, detail}` (files
  declared and no bucket) and `:release_conflict`.
  """
  @spec create(Project.t(), ApiKey.t(), term()) ::
          {:ok, created()}
          | {:error,
             :release_conflict
             | {:object_store_unconfigured, String.t()}
             | {:invalid_body, DocumentErrors.errors()}}
  def create(%Project{} = project, %ApiKey{} = api_key, body) do
    with {:ok, attrs} <- validate(body),
         :ok <- check_storage(attrs) do
      Repo.transaction(fn -> create_locked(project, api_key, attrs) end)
    end
  end

  defp check_storage(%{files: []}), do: :ok

  defp check_storage(_attrs) do
    if ObjectStore.configured?(),
      do: :ok,
      else:
        {:error,
         {:object_store_unconfigured,
          "Release files need object storage, which is not configured; create the " <>
            "release with files [] or configure a bucket"}}
  end

  defp create_locked(project, api_key, attrs) do
    Repo.query!(
      "SELECT pg_advisory_xact_lock(hashtextextended('release:' || $1 || ':' || $2, 0))",
      [project.id, attrs.version],
      log: false
    )

    now = DateTime.utc_now()

    case Repo.get_by(Release, project_id: project.id, version: attrs.version) do
      nil ->
        insert(project, api_key, attrs, now)

      %Release{} = stored ->
        cond do
          expired?(stored, now) ->
            Repo.delete!(stored)
            insert(project, api_key, attrs, now)

          stored.digest != attrs.digest ->
            Repo.rollback(:release_conflict)

          stored.status == "draft" ->
            stored = Repo.preload(stored, files: from(f in ReleaseFile, order_by: f.name))
            %{release: stored, created: false, uploads: presign(stored.files)}

          true ->
            stored = Repo.preload(stored, files: from(f in ReleaseFile, order_by: f.name))
            %{release: stored, created: false, uploads: []}
        end
    end
  end

  defp insert(project, api_key, attrs, now) do
    release =
      Repo.insert!(%Release{
        project_id: project.id,
        version: attrs.version,
        commit: attrs.commit,
        notes: attrs.notes,
        status: "draft",
        digest: attrs.digest,
        file_count: length(attrs.files),
        expires_at: DateTime.add(now, @draft_ttl_seconds, :second),
        account_user_id: api_key.account_user_id,
        api_key_id: api_key.id
      })

    files =
      Enum.map(attrs.files, fn file ->
        id = Ecto.UUID.generate()

        Repo.insert!(%ReleaseFile{
          id: id,
          release_id: release.id,
          name: file["name"],
          object_key: ReleaseFile.object_key(project.id, release.id, id),
          size: file["size"],
          sha256: file["sha256"],
          content_type: file["content_type"]
        })
      end)

    %{release: %{release | files: files}, created: true, uploads: presign(files)}
  end

  defp presign(files) do
    {expires_at, signed} = Caches.presign_uploads(ReleaseFile, files)

    Enum.map(signed, fn {file, url, headers} ->
      %{
        name: file.name,
        upload_url: url,
        upload_headers: headers,
        upload_url_expires_at: expires_at
      }
    end)
  end

  ## Validation

  defp validate(body) do
    spec =
      {:object,
       %{
         "version" => {:fun, &version_errors/2, :version},
         "commit" => {:fun, &commit_errors/2, :commit},
         "notes" => {:omit, {:fun, &notes_errors/2, :notes}},
         "files" => {:omit, {:list, file_spec(), max: @max_files}}
       }}

    with [] <- Shape.check(body, spec, []),
         body_files = Map.get(body, "files", []),
         [] <- duplicate_names(body_files) do
      files = Enum.sort_by(body_files, & &1["name"])
      notes = Map.get(body, "notes", "")

      digest =
        JsonDocument.digest(%{"commit" => body["commit"], "notes" => notes, "files" => files})

      {:ok,
       %{
         version: body["version"],
         commit: body["commit"],
         notes: notes,
         files: files,
         digest: digest
       }}
    else
      errors -> {:error, {:invalid_body, errors_map(errors)}}
    end
  end

  defp errors_map(errors) when is_map(errors), do: errors
  defp errors_map(errors), do: DocumentErrors.render(errors)

  defp file_spec do
    {:object,
     %{
       "name" => {:fun, &name_errors(&1, &2, @max_name_bytes, "name"), :file_name},
       "size" => {:fun, &size_errors/2, :size},
       "sha256" => {:fun, &sha256_errors/2, :sha256},
       "content_type" => {:fun, &content_type_errors/2, :content_type}
     }}
  end

  defp version_errors(value, path) do
    if is_binary(value) and String.downcase(value, :ascii) == "latest",
      do: [{path, "'latest' is reserved regardless of capitalization; choose another version"}],
      else: name_errors(value, path, @max_version_bytes, "version")
  end

  defp name_errors(value, path, max, what) when is_binary(value) do
    if byte_size(value) in 1..max and Regex.match?(@name_format, value),
      do: [],
      else: [{path, "#{what} must be 1 to #{max} bytes matching #{@name_rule}, such as 1.2.0"}]
  end

  defp name_errors(_value, path, max, what),
    do: [{path, "#{what} must be a string of 1 to #{max} bytes matching #{@name_rule}"}]

  defp commit_errors(value, path) when is_binary(value) do
    if Regex.match?(@commit_format, value),
      do: [],
      else: [{path, "commit must be a full commit SHA: 40 or 64 lowercase hex characters"}]
  end

  defp commit_errors(_value, path),
    do: [{path, "commit must be a full commit SHA: 40 or 64 lowercase hex characters"}]

  defp notes_errors(value, path) when is_binary(value) do
    if byte_size(value) <= @max_notes_bytes,
      do: [],
      else: [{path, "notes must be at most #{@max_notes_bytes} bytes of Markdown; shorten them"}]
  end

  defp notes_errors(_value, path), do: [{path, "notes must be a string of Markdown"}]

  defp size_errors(value, _path) when is_integer(value) and value in 1..@max_file_bytes,
    do: []

  defp size_errors(_value, path),
    do: [{path, "size must be an integer from 1 to #{@max_file_bytes} bytes"}]

  defp sha256_errors(value, path) when is_binary(value) do
    if Regex.match?(@sha256_format, value),
      do: [],
      else: [
        {path, "sha256 must be 64 lowercase hex characters, the SHA-256 of the file's bytes"}
      ]
  end

  defp sha256_errors(_value, path),
    do: [{path, "sha256 must be 64 lowercase hex characters, the SHA-256 of the file's bytes"}]

  defp content_type_errors(value, path) when is_binary(value) do
    if byte_size(value) <= @max_content_type_bytes and Regex.match?(@media_type, value),
      do: [],
      else: [{path, content_type_message()}]
  end

  defp content_type_errors(_value, path), do: [{path, content_type_message()}]

  defp content_type_message,
    do:
      "content_type must be a type/subtype media type of at most " <>
        "#{@max_content_type_bytes} bytes, such as application/gzip"

  defp duplicate_names(files) do
    case files |> Enum.frequencies_by(& &1["name"]) |> Enum.filter(fn {_, n} -> n > 1 end) do
      [] ->
        []

      repeated ->
        names = repeated |> Enum.map(&elem(&1, 0)) |> Enum.sort() |> Enum.join(", ")
        %{"files" => ["declare each file name once; these names repeat: #{names}"]}
    end
  end

  ## Publish

  @doc """
  Publishes a draft once every file's object is in the store with its
  declared size and SHA-256, recording a `release_published` event. A
  published release is returned again with no event. Errors: `:not_found`
  (unknown version or expired draft), `{:invalid_body, %{"files" => …}}`
  naming the missing or differing files (the release stays a draft), and
  `:object_store_unavailable`.
  """
  @spec publish(Project.t(), ApiKey.t(), String.t()) ::
          {:ok, Release.t()}
          | {:error,
             :not_found | :object_store_unavailable | {:invalid_body, DocumentErrors.errors()}}
  def publish(%Project{} = project, %ApiKey{} = api_key, version) do
    with {:ok, release} <- get(project, version) do
      case release.status do
        "published" -> {:ok, release}
        "draft" -> check_and_publish(project, api_key, release)
      end
    end
  end

  defp check_and_publish(project, api_key, release) do
    checks =
      Enum.map(release.files, &{&1, ObjectStore.check(&1.object_key, &1.size, &1.sha256)})

    cond do
      Enum.any?(checks, &match?({_file, :unavailable}, &1)) ->
        {:error, :object_store_unavailable}

      Enum.any?(checks, &match?({_file, :bad}, &1)) ->
        failing = for({file, :bad} <- checks, do: file.name) |> Enum.sort() |> Enum.join(", ")

        {:error,
         {:invalid_body,
          %{
            "files" => [
              "are missing from the store or differ from their declared size or SHA-256: " <>
                failing <> "; upload them again, or create the release again for fresh URLs"
            ]
          }}}

      true ->
        mark_published(project, api_key, release)
    end
  end

  defp mark_published(project, api_key, release) do
    Repo.transaction(fn ->
      now = DateTime.utc_now()

      {count, _rows} =
        Repo.update_all(
          from(r in Release,
            where: r.id == ^release.id and r.status == "draft" and r.expires_at > ^now
          ),
          set: [status: "published", published_at: now, expires_at: nil]
        )

      if count == 1 do
        ProjectEvents.record(
          project.id,
          nil,
          "release_published",
          %{
            "version" => release.version,
            "commit" => release.commit,
            "file_count" => release.file_count
          },
          Review.cli_actor(api_key)
        )

        %{release | status: "published", published_at: now, expires_at: nil}
      else
        already_published(release)
      end
    end)
  end

  # Another publish won the race, or the draft expired or was deleted.
  defp already_published(release) do
    case Repo.get(Release, release.id) do
      %Release{status: "published"} = published -> %{published | files: release.files}
      _other -> Repo.rollback(:not_found)
    end
  end

  ## Reads

  @doc """
  The release `version` of the project with its files sorted by name, or
  `:not_found` (also for an expired draft).
  """
  @spec get(Project.t(), String.t()) :: {:ok, Release.t()} | {:error, :not_found}
  def get(%Project{id: project_id}, version) when is_binary(version) do
    now = DateTime.utc_now()

    release =
      Repo.one(
        from r in Release,
          where: r.project_id == ^project_id and r.version == ^version,
          where: r.status == "published" or r.expires_at > ^now,
          preload: [files: ^from(f in ReleaseFile, order_by: f.name)]
      )

    if release, do: {:ok, release}, else: {:error, :not_found}
  end

  @doc """
  A file of a `published` release, or `:not_found` for a draft, an
  unknown version or an unknown name.
  """
  @spec get_published_file(Project.t(), String.t(), String.t()) ::
          {:ok, ReleaseFile.t()} | {:error, :not_found}
  def get_published_file(%Project{id: project_id}, version, name) do
    file =
      Repo.one(
        from f in ReleaseFile,
          join: r in assoc(f, :release),
          where:
            r.project_id == ^project_id and r.version == ^version and r.status == "published" and
              f.name == ^name
      )

    if file, do: {:ok, file}, else: {:error, :not_found}
  end

  @doc "Presigns a download of a file's object. The URL must not be logged."
  @spec download_url(ReleaseFile.t()) :: String.t()
  def download_url(%ReleaseFile{} = file) do
    ObjectStore.presign_get(file.object_key, %{
      expires_in: Caches.setting(:cache_download_url_ttl_seconds)
    })
  end

  @doc """
  One page of the project's releases, newest first (ties by id), expired
  drafts left out. Params: `"limit"` (1 to #{@max_page_size}, default
  #{@default_page_size}), `"cursor"`, and the exact filters `"commit"` and
  `"status"` (`draft` or `published`).
  """
  @spec list(Project.t(), map()) ::
          {:ok, %{releases: [Release.t()], next_cursor: String.t() | nil}}
          | {:error, Ecto.Changeset.t()}
  def list(%Project{id: project_id}, params) do
    with {:ok, filters} <- list_params(params) do
      now = DateTime.utc_now()

      releases =
        Release
        |> where([r], r.project_id == ^project_id)
        |> where([r], r.status == "published" or r.expires_at > ^now)
        |> filter(:commit, filters.commit)
        |> filter(:status, filters.status)
        |> KeysetCursor.before(:inserted_at, filters.cursor)
        |> order_by(desc: :inserted_at, desc: :id)
        |> limit(^(filters.limit + 1))
        |> Repo.all()

      {page, rest} = Enum.split(releases, filters.limit)
      next = if rest != [], do: page |> List.last() |> time_id_cursor()
      {:ok, %{releases: page, next_cursor: next}}
    end
  end

  defp filter(query, _field, nil), do: query
  defp filter(query, field, value), do: where(query, [r], field(r, ^field) == ^value)

  defp list_params(params) do
    types = %{limit: :integer, cursor: :string, commit: :string, status: :string}

    {%{limit: @default_page_size, cursor: nil, commit: nil, status: nil}, types}
    |> Ecto.Changeset.cast(params, Map.keys(types), empty_values: [])
    |> Ecto.Changeset.validate_number(:limit,
      greater_than_or_equal_to: 1,
      less_than_or_equal_to: @max_page_size
    )
    |> Ecto.Changeset.validate_format(:commit, @commit_format,
      message: "must be a full commit SHA: 40 or 64 lowercase hex characters"
    )
    |> Ecto.Changeset.validate_inclusion(:status, ~w(draft published),
      message: "must be draft or published"
    )
    |> KeysetCursor.put_cursor(
      &KeysetCursor.decode_time_id/1,
      "is not a cursor from this list; pass the next_cursor of the previous page"
    )
    |> Ecto.Changeset.apply_action(:list)
  end

  defp time_id_cursor(%Release{inserted_at: inserted_at, id: id}),
    do: KeysetCursor.encode_time_id(inserted_at, id)

  ## Delete

  @doc """
  Deletes the release `version` (draft, including an expired draft the
  sweep has not deleted yet, or published) and its files; deleting the
  file rows queues their objects for deletion. No event is recorded.
  `:release_deployed` while a deployment names it, `:not_found` for an
  unknown version.
  """
  @spec delete(Project.t(), String.t()) :: :ok | {:error, :not_found | :release_deployed}
  def delete(%Project{id: project_id}, version) when is_binary(version) do
    case Repo.get_by(Release, project_id: project_id, version: version) do
      nil ->
        {:error, :not_found}

      %Release{} = release ->
        release
        |> Ecto.Changeset.change()
        |> Ecto.Changeset.foreign_key_constraint(:deployments,
          name: :deployments_release_id_fkey
        )
        |> Repo.delete(stale_error_field: :id)
        |> case do
          {:ok, _release} -> :ok
          {:error, %Ecto.Changeset{errors: errors}} -> delete_error(errors)
        end
    end
  end

  defp delete_error(errors) do
    if Keyword.has_key?(errors, :deployments),
      do: {:error, :release_deployed},
      else: {:error, :not_found}
  end

  defp expired?(%Release{status: "draft", expires_at: expires_at}, now),
    do: not DateTime.after?(expires_at, now)

  defp expired?(%Release{}, _now), do: false
end
