defmodule GoodFlowsWeb.Api.V1.QuestionJSON do
  @moduledoc "Renders builders' questions with their answers (private keys only)."

  alias GoodFlows.Accounts.AccountUser
  alias GoodFlows.OrchestratorDecisions.Question

  @doc "Renders one question."
  def show(%{question: question}), do: %{data: data(question)}

  @doc "Renders a change request's questions, in order."
  def index(%{questions: questions}), do: %{data: Enum.map(questions, &data/1)}

  defp data(%Question{} = question) do
    %{
      id: question.id,
      question: question.question,
      recommendation: question.recommendation,
      risk: question.risk,
      state: if(question.answered_at, do: "answered", else: "open"),
      asked_by: by(question.asked_by_account_user, question.asked_by_api_key_id),
      inserted_at: DateTime.to_iso8601(question.inserted_at),
      answer: question.answered_at && answer(question)
    }
  end

  defp answer(question) do
    %{
      answer: question.answer,
      note: question.note,
      by_orchestrator: question.by_orchestrator,
      answered_by: by(question.answered_by_account_user, question.answered_by_api_key_id),
      answered_at: DateTime.to_iso8601(question.answered_at)
    }
  end

  defp by(%AccountUser{user_id: user_id}, key_id), do: %{user_id: user_id, key_id: key_id}
  defp by(nil, key_id), do: %{user_id: nil, key_id: key_id}
end
