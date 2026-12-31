defmodule GoodFlowsWeb.Schemas.VerdictReason do
  @moduledoc "OpenAPI schema for one verdict reason."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "VerdictReason",
    description:
      "One rule that fired. `rule` plus `subject` identifies the reason. Public keys " <>
        "see `subject` and `message` as null.",
    type: :object,
    required: [:rule, :outcome, :subject, :message],
    properties: %{
      rule: %Schema{
        type: :string,
        enum: ~w(git_facts_missing claims_missing required_workflow_missing
          required_workflow_failed one_way_door proof_below_minimum open_items path_match
          max_changed_files max_changed_lines scenario_set_approval scenario_set_missing
          diff_only_set diff_set_weakened diff_set_revision scenario_results_missing must_failed should_failed
          should_not_run spec_gap unmapped_area undriven_feature feature_index_missing
          parent_not_merged parent_closed dependency_not_merged merge_result_ungraded
          merge_result_failed merge_conflict_resolved merge_result_workflow_missing
          merge_result_workflow_failed required_workflow_unqualified
          merge_result_workflow_unqualified code_review_missing code_review_failed
          code_review_needs_person)
      },
      outcome: %Schema{type: :string, enum: ~w(pending blocked needs_review)},
      subject: %Schema{
        type: :array,
        items: %Schema{type: :string},
        nullable: true,
        description:
          "Sorted unless the rule defines an order (`path_match`: glob first; scenario " <>
            "rules and `merge_result_failed`: `[source, id]`; `spec_gap`: `[capability, " <>
            "requirement, scenario]`; `parent_not_merged` and `parent_closed`: `[parent number]`; " <>
            "`dependency_not_merged`: `[change id]`; " <>
            "`merge_result_ungraded`: `[lease base]`; `merge_conflict_resolved`: " <>
            ~s(`[glob or "feature:<id>", patch_id or "commit:<commit>", resolved paths...]`; ) <>
            "`merge_result_workflow_missing` and `merge_result_workflow_failed`: " <>
            "`[workflow]`, on the resolved merge commit; `required_workflow_unqualified` " <>
            "and `merge_result_workflow_unqualified`: `[workflow, detail]`, where `detail` " <>
            "is the assessment's `detail`; `code_review_failed` and " <>
            "`code_review_needs_person`: `[review_id]`)"
      },
      message: %Schema{type: :string, nullable: true}
    }
  })
end
