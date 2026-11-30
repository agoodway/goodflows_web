defmodule GoodFlows.StoredChanges.VersionArtifact do
  @moduledoc """
  One artifact of a stored change version: its `path` under `artifacts/`
  and the project's object of its SHA-256, whose `size` and
  `content_type` every version declaring the digest lists.
  """
  use Ecto.Schema

  alias GoodFlows.StoredChanges.{Object, Version}

  @type t :: %__MODULE__{}

  @primary_key false
  @foreign_key_type :binary_id

  schema "stored_change_version_artifacts" do
    field :path, :string, primary_key: true

    belongs_to :version, Version, primary_key: true
    belongs_to :object, Object
  end
end
