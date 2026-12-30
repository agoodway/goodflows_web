defmodule GoodFlows.Repo.Migrations.CreateOrchestratorDecisions do
  @moduledoc """
  Creates `change_request_questions`: the questions a builder posts on a
  change request, in `position` order, each with its one answer in the
  same row (null while open) and whether the project's orchestrator gave
  it. It also creates `merge_approvals`: the orchestrator's yes to merging
  a change request, at most one per change request. Rows go with their
  change request and outlive the members and keys that wrote them.
  """
  use Ecto.Migration

  def change do
    create table(:change_request_questions, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :change_request_id,
          references(:change_requests, type: :binary_id, on_delete: :delete_all),
          null: false

      add :position, :integer, null: false
      add :question, :text, null: false
      add :recommendation, :text
      add :risk, :text, null: false

      add :asked_by_account_user_id,
          references(:account_users, type: :binary_id, on_delete: :nilify_all)

      add :asked_by_api_key_id, references(:api_keys, type: :binary_id, on_delete: :nilify_all)
      add :inserted_at, :utc_datetime_usec, null: false

      add :answer, :text
      add :note, :text
      add :by_orchestrator, :boolean

      add :answered_by_account_user_id,
          references(:account_users, type: :binary_id, on_delete: :nilify_all)

      add :answered_by_api_key_id,
          references(:api_keys, type: :binary_id, on_delete: :nilify_all)

      add :answered_at, :utc_datetime_usec
    end

    create constraint(:change_request_questions, :change_request_questions_risk_check,
             check: "risk IN ('ordinary', 'risky')"
           )

    create constraint(:change_request_questions, :change_request_questions_answer_check,
             check:
               "(answer IS NULL) = (answered_at IS NULL) AND " <>
                 "(answer IS NULL) = (by_orchestrator IS NULL) AND " <>
                 "(note IS NULL OR answer IS NOT NULL)"
           )

    create unique_index(:change_request_questions, [:change_request_id, :position])
    create index(:change_request_questions, [:asked_by_account_user_id])
    create index(:change_request_questions, [:asked_by_api_key_id])
    create index(:change_request_questions, [:answered_by_account_user_id])
    create index(:change_request_questions, [:answered_by_api_key_id])

    create table(:merge_approvals, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :change_request_id,
          references(:change_requests, type: :binary_id, on_delete: :delete_all),
          null: false

      add :note, :text
      add :account_user_id, references(:account_users, type: :binary_id, on_delete: :nilify_all)
      add :api_key_id, references(:api_keys, type: :binary_id, on_delete: :nilify_all)
      add :approved_at, :utc_datetime_usec, null: false
    end

    create unique_index(:merge_approvals, [:change_request_id])
    create index(:merge_approvals, [:account_user_id])
    create index(:merge_approvals, [:api_key_id])
  end
end
