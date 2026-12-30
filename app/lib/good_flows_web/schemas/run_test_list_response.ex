defmodule GoodFlowsWeb.Schemas.RunTestListResponse do
  @moduledoc """
  OpenAPI schema for one page of the tests of a workflow run's test reports.
  """
  require OpenApiSpex

  alias GoodFlows.TestReports.RunTests
  alias GoodFlows.TestReports.Validator
  alias GoodFlowsWeb.Schemas.{TestIdentity, WorkflowRunParts}
  alias OpenApiSpex.Schema

  @outcome %Schema{type: :string, enum: Validator.outcomes()}
  @duration %Schema{type: :integer, minimum: 0, nullable: true}

  @test_properties Map.merge(TestIdentity.properties(), %{
                     partition: %Schema{type: :string, nullable: true},
                     report_id: %Schema{
                       type: :string,
                       description: "`report_id` of its report in `reports`"
                     },
                     outcome: %{@outcome | description: "Outcome of the last attempt"},
                     duration_us: %{
                       @duration
                       | description: "Microseconds of the last attempt, as reported"
                     },
                     retried: %Schema{
                       type: :boolean,
                       description: "Whether it passed after a failed or errored attempt"
                     },
                     attempts: %Schema{
                       type: :array,
                       description: "Every attempt in the report, oldest first",
                       items: %Schema{
                         type: :object,
                         additionalProperties: false,
                         required: [:outcome, :duration_us],
                         properties: %{outcome: @outcome, duration_us: @duration}
                       }
                     }
                   })

  OpenApiSpex.schema(%{
    title: "RunTestListResponse",
    type: :object,
    required: [:data, :next_cursor, :counts, :reports],
    properties: %{
      data: %Schema{
        type: :array,
        items: %Schema{
          type: :object,
          additionalProperties: false,
          required: Map.keys(@test_properties),
          properties: @test_properties
        }
      },
      next_cursor: %Schema{
        type: :string,
        nullable: true,
        description: "Pass as `cursor` for the next page. Null on the last page."
      },
      counts: %Schema{
        type: :object,
        additionalProperties: false,
        description:
          "Tests under each `outcome` value that match `job` and `search`, whatever " <>
            "`outcome` asks for.",
        required: RunTests.outcomes(),
        properties: Map.new(RunTests.outcomes(), &{&1, %Schema{type: :integer, minimum: 0}})
      },
      reports: %Schema{
        type: :array,
        items: WorkflowRunParts.report_summary(),
        description:
          "Every test report of the run, whatever the filters, ordered by `job` then " <>
            "`report_id`. An `incomplete` report was cut off and may be missing tests."
      }
    }
  })
end
