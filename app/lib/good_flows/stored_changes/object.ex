defmodule GoodFlows.StoredChanges.Object do
  @moduledoc """
  One artifact object of a project, stored once per SHA-256: the `size`
  and `content_type` the first declaration fixed, the server-named
  `object_key`, whether a commit or push found it in the store with that
  size and SHA-256 (`verified`), and when its last presigned upload URL
  expires.
  """
  use Ecto.Schema

  @type t :: %__MODULE__{}

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "stored_change_objects" do
    field :project_id, :binary_id
    field :sha256, :string
    field :size, :integer
    field :content_type, :string
    field :object_key, :string
    field :verified, :boolean, default: false
    field :upload_expires_at, :utc_datetime_usec

    timestamps(type: :utc_datetime_usec, updated_at: false)
  end

  @doc "The object key of artifact object row `id` in `project_id`."
  @spec object_key(Ecto.UUID.t(), Ecto.UUID.t()) :: String.t()
  def object_key(project_id, id), do: "stored-changes/#{project_id}/#{id}"
end
