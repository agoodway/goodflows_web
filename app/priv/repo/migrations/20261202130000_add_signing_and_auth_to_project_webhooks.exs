defmodule GoodFlows.Repo.Migrations.AddSigningAndAuthToProjectWebhooks do
  @moduledoc """
  Adds Standard Webhooks signing and the optional bearer token to
  `project_webhooks`, all stored encrypted with `GoodFlows.Vault`:

  - `auth_token`: sent as `Authorization: Bearer <auth_token>`, or null.
  - `signing_secret`: the current `whsec_` secret. Nullable: release
    migrations do not start the vault, and the code before this change
    may insert webhooks while it still serves, so `GoodFlows.Webhooks`
    gives a webhook without one a secret before its next delivery attempt.
  - `previous_signing_secret` and `signing_secret_rotated_at`: the secret
    the latest rotation replaced, which also signs for 24 hours after it.
  """
  use Ecto.Migration

  def change do
    alter table(:project_webhooks) do
      add :auth_token, :binary
      add :signing_secret, :binary
      add :previous_signing_secret, :binary
      add :signing_secret_rotated_at, :utc_datetime_usec
    end
  end
end
