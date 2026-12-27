defmodule GoodFlowsWeb.Schemas.ReviewPolicyResponse do
  @moduledoc "OpenAPI schema for a single review policy version response."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  @strict_authorization %Schema{
    type: :string,
    enum: ~w(available unavailable),
    description:
      "`available` when the server's producer binding verifies who produced a run, so " <>
        "a strict workflow (`evidence.required_jobs`) can qualify. `unavailable` when it " <>
        "verifies nothing: strict floors are advisory, their assessments are shown but " <>
        "never satisfy a verdict."
  }

  @doc """
  The `strict_authorization` property of every review policy response:
  whether this server can authorize strict (`evidence.required_jobs`)
  evidence.
  """
  @spec strict_authorization() :: Schema.t()
  def strict_authorization, do: @strict_authorization

  OpenApiSpex.schema(%{
    title: "ReviewPolicyResponse",
    type: :object,
    required: [:data, :strict_authorization],
    properties: %{
      data: GoodFlowsWeb.Schemas.ReviewPolicyVersion,
      strict_authorization: @strict_authorization
    }
  })
end
