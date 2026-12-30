defmodule GoodFlows.Repo.Migrations.CreateCodeReviews do
  @moduledoc """
  Creates `code_reviews`: the `code-review/1` documents of a change
  request, in `position` order. The finding counts are kept beside the
  findings so a list reads neither findings nor reports. Rows go with
  their change request and outlive the members and keys that posted them.
  """
  use Ecto.Migration

  def change do
    create table(:code_reviews, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :change_request_id,
          references(:change_requests, type: :binary_id, on_delete: :delete_all),
          null: false

      add :position, :integer, null: false
      add :review_id, :uuid, null: false
      add :digest, :binary, null: false
      add :commit, :text, null: false
      add :dirty, :boolean, null: false
      add :reviewer_name, :text, null: false
      add :reviewer_model, :text
      add :outcome, :text, null: false
      add :blocker_count, :integer, null: false
      add :should_fix_count, :integer, null: false
      add :note_count, :integer, null: false
      add :findings, :map, null: false
      add :report, :text, null: false
      add :account_user_id, references(:account_users, type: :binary_id, on_delete: :nilify_all)
      add :api_key_id, references(:api_keys, type: :binary_id, on_delete: :nilify_all)
      add :inserted_at, :utc_datetime_usec, null: false
    end

    create unique_index(:code_reviews, [:change_request_id, :review_id])
    create unique_index(:code_reviews, [:change_request_id, :position])
    create index(:code_reviews, [:account_user_id])
    create index(:code_reviews, [:api_key_id])
  end
end
