defmodule GoodFlowsWeb.Schemas.WorkflowEvidence do
  @moduledoc """
  OpenAPI schema for how one required workflow stands on one commit, as
  `GoodFlows.ChangeRequests.Evidence` assessed it for a verdict.
  """
  require OpenApiSpex

  alias GoodFlows.ChangeRequests.Evidence
  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "WorkflowEvidence",
    description:
      "`qualified`: the deciding run counts. `failed`: it failed (the check is blocked). " <>
        "`unqualified`: a run exists but cannot count, `detail` naming why (the check is " <>
        "pending). `missing`: no run decides it. `strict` is true when the policy names " <>
        "the workflow in `evidence.required_jobs`; a strict workflow never qualifies " <>
        "while the review policy's `strict_authorization` is `unavailable`.",
    type: :object,
    required: [:state, :run_id, :detail, :strict],
    properties: %{
      state: %Schema{type: :string, enum: ~w(qualified failed unqualified missing)},
      run_id: %Schema{
        type: :string,
        format: :uuid,
        nullable: true,
        description:
          "The `run_id` judged. Null for `missing` and when no run could be ordered " <>
            "(such as `ambiguous_order` or `untrusted_producer`)."
      },
      detail: %Schema{
        type: :string,
        nullable: true,
        enum: Evidence.details(),
        description: "Set only when `state` is `unqualified`."
      },
      strict: %Schema{type: :boolean}
    }
  })
end
