defmodule GoodFlows.Repo.Migrations.AddAccountUserToStoredChangePushes do
  @moduledoc """
  Lets a pending push belong to a membership instead of a key. A push
  made with an API key keeps `api_key_id`; one a signed-in member saved
  in the dashboard has no key and sets `account_user_id`, the only
  membership that may resend or commit it. Exactly one of the two is
  set. Removing the membership ends its pending pushes, as deleting a
  key ends that key's.
  """
  use Ecto.Migration

  def change do
    alter table(:stored_change_pushes) do
      modify :api_key_id, :binary_id, null: true, from: {:binary_id, null: false}

      add :account_user_id,
          references(:account_users, type: :binary_id, on_delete: :delete_all)
    end

    create constraint(:stored_change_pushes, :stored_change_pushes_one_owner,
             check: "(api_key_id IS NULL) <> (account_user_id IS NULL)"
           )

    create index(:stored_change_pushes, [:project_id, :account_user_id, :body_sha256])
    create index(:stored_change_pushes, [:account_user_id])
  end
end
