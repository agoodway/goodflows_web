defmodule GoodFlows.Releases.ReleaseFile do
  @moduledoc """
  One declared file of a release: its `name`, the server-named
  `object_key`, the declared `size`, `sha256` and `content_type`, and when
  its last presigned upload URL expires.
  """
  use Ecto.Schema

  alias GoodFlows.Releases.Release

  @type t :: %__MODULE__{}

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "release_files" do
    field :name, :string
    field :object_key, :string
    field :size, :integer
    field :sha256, :string
    field :content_type, :string
    field :upload_expires_at, :utc_datetime_usec

    belongs_to :release, Release
  end

  @doc "The object key of a file of release `release_id` in `project_id`."
  @spec object_key(Ecto.UUID.t(), Ecto.UUID.t(), Ecto.UUID.t()) :: String.t()
  def object_key(project_id, release_id, file_id),
    do: "releases/#{project_id}/#{release_id}/#{file_id}"
end
