defmodule GoodFlows.Repo.Migrations.AddReappliedFromToReviewAnswers do
  @moduledoc """
  Adds `reapplied_from` to `review_answers`: for an answer a person
  re-applied from an earlier head, the answer it copied (`answer_id`,
  `head`) and the person and time of the original decision
  (`answered_by` with `user_id` and `key_id`, `answered_at`), kept as a
  snapshot so it stays readable after the copied answer is replaced or
  withdrawn. Null for every other answer. The column is nullable, so
  adding it rewrites no rows.
  """
  use Ecto.Migration

  def change do
    alter table(:review_answers) do
      add :reapplied_from, :map
    end
  end
end
