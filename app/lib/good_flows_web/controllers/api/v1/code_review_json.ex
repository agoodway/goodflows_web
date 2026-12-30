defmodule GoodFlowsWeb.Api.V1.CodeReviewJSON do
  @moduledoc """
  Renders code reviews. Public keys (`redact?: true`) see the outline: a
  review's `reviewer`, `posted_by`, `findings` and `report` are null.
  """

  alias GoodFlows.Accounts.AccountUser
  alias GoodFlows.CodeReviews.CodeReview

  @doc "Renders a change request's reviews, in order, without findings and reports."
  def index(%{reviews: reviews, redact?: redact?}),
    do: %{data: Enum.map(reviews, &summary(&1, redact?))}

  @doc "Renders one review with its findings and report."
  def show(%{review: %CodeReview{} = review, redact?: redact?}) do
    content = %{findings: review.findings, report: review.report}
    content = if redact?, do: Map.new(content, fn {key, _value} -> {key, nil} end), else: content
    %{data: review |> summary(redact?) |> Map.merge(content)}
  end

  defp summary(review, redact?) do
    %{
      review_id: review.review_id,
      commit: review.commit,
      dirty: review.dirty,
      covers_head: review.covers_head,
      outcome: review.outcome,
      reviewer: if(redact?, do: nil, else: reviewer(review)),
      finding_counts: %{
        blocker: review.blocker_count,
        should_fix: review.should_fix_count,
        note: review.note_count
      },
      posted_by: if(redact?, do: nil, else: posted_by(review)),
      inserted_at: DateTime.to_iso8601(review.inserted_at)
    }
  end

  defp reviewer(%{reviewer_name: name, reviewer_model: nil}), do: %{name: name}
  defp reviewer(%{reviewer_name: name, reviewer_model: model}), do: %{name: name, model: model}

  defp posted_by(%{account_user: %AccountUser{user_id: user_id}, api_key_id: key_id}),
    do: %{user_id: user_id, key_id: key_id}

  defp posted_by(%{account_user: nil, api_key_id: key_id}), do: %{user_id: nil, key_id: key_id}
end
