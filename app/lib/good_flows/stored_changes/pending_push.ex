defmodule GoodFlows.StoredChanges.PendingPush do
  @moduledoc """
  A push whose artifacts are not all stored yet. `body` is the pushed
  JSON body, validated again when it commits; `body_sha256` is the
  SHA-256 of its raw bytes, so the same body sent again from the same key
  reuses the push. `status` is `pending` until the first successful
  commit, then `committed` with the version and status that commit
  answered (`result_*`), which a repeated commit answers again until
  `expires_at`. Its owner, the only one that may resend or commit it, is
  `api_key_id`, the pushing key, or for a dashboard save, which has no
  key, `account_user_id`, the membership that saved; exactly one is set.
  """
  use Ecto.Schema

  @type t :: %__MODULE__{}

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "stored_change_pushes" do
    field :project_id, :binary_id
    field :change_id, :string
    field :api_key_id, :binary_id
    field :account_user_id, :binary_id
    field :body_sha256, :binary
    field :body, :map
    field :status, :string
    field :expires_at, :utc_datetime_usec
    field :result_version_id, :binary_id
    field :result_status, :string
    field :result_replaced, :integer

    timestamps(type: :utc_datetime_usec, updated_at: false)
  end
end
