defmodule GoodFlowsWeb.Schemas.RunTestListResponse do
  @moduledoc """
  OpenAPI schema for one page of the tests of a workflow run's test reports.
  """
  require OpenApiSpex

  alias GoodFlows.TestReports.RunTests
  alias GoodFlows.TestReports.Validator
  alias GoodFlowsWeb.Schemas.WorkflowRunParts
  alias OpenApiSpex.Schema

  @outcome %Schema{type: :string, enum: Validator.outcomes()}
  @duration %Schema{type: :integer, minimum: 0, nullable: true}

  @test_properties %{
    job: %Schema{type: :string},
    partition: %Schema{type: :string, nullable: true},
    report_id: %Schema{type: :string, description: "`report_id` of its report in `reports`"},
    group: %Schema{type: :string},
    path: %Schema{type: :array, items: %Schema{type: :string}},
    name: %Schema{type: :string},
    parameter_id: %Schema{
      nullable: true,
      anyOf: [
        %Schema{type: :integer, nullable: true},
        %Schema{type: :string, nullable: true},
        %Schema{type: :boolean, nullable: true}
      ],
      description:
        "`meta.parameter_id` of the test, which tells the parameter sets of one test " <>
          "apart. Null when there is none."
    },
    file: %Schema{type: :string, nullable: true},
    line: %Schema{type: :integer, nullable: true},
    outcome: %{@outcome | description: "Outcome of the last attempt"},
    duration_us: %{@duration | description: "Microseconds of the last attempt, as reported"},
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
  }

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
