defmodule GoodFlows.Repo.Migrations.AddCarryFieldsToReviewAnswers do
  @moduledoc """
  Adds `content_digest` (the SHA-256 of the item's content when the answer
  was given, null for answers stored before it existed, which never carry)
  and `carried_from` (`answer_id`, `head`, `answered_at`, `push_key_id`
  for an answer carried to a head with an identical diff, else null) to
  `review_answers`. Both columns are nullable, so adding them rewrites no
  rows.
  """
  use Ecto.Migration

  def change do
    alter table(:review_answers) do
      add :content_digest, :binary
      add :carried_from, :map
    end
  end
end
