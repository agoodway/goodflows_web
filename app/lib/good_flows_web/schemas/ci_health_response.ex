defmodule GoodFlowsWeb.Schemas.CiHealthResponse do
  @moduledoc "OpenAPI schema for the CI health of one workflow."
  require OpenApiSpex

  alias GoodFlowsWeb.Schemas.TestIdentity
  alias OpenApiSpex.Schema

  object = fn properties, more ->
    struct!(
      %Schema{
        type: :object,
        additionalProperties: false,
        required: Map.keys(properties),
        properties: properties
      },
      more
    )
  end

  list = fn properties, description ->
    %Schema{type: :array, items: object.(properties, []), description: description}
  end

  count = fn description -> %Schema{type: :integer, minimum: 0, description: description} end

  median = fn description, nullable ->
    %Schema{type: :integer, minimum: 0, nullable: nullable, description: description}
  end

  window = fn description ->
    object.(
      %{
        from: %Schema{
          type: :string,
          format: :"date-time",
          description: "A run that started at this second is in the window before"
        },
        to: %Schema{
          type: :string,
          format: :"date-time",
          description: "A run that started at this second is in this window"
        },
        runs: count.("Runs that count"),
        capped: %Schema{
          type: :boolean,
          description: "Whether more runs matched, so that only the newest count"
        }
      },
      description: description
    )
  end

  environment_window =
    object.(
      %{
        runs: count.("Runs of this environment that count"),
        runs_with_test_reports: count.("How many of them have a test report")
      },
      []
    )

  slow_test =
    Map.merge(TestIdentity.properties(), %{
      median_duration_us: median.("Median microseconds when it passed", false),
      runs: count.("Runs behind the median; a low number is weak evidence"),
      previous_median_duration_us:
        median.("The same over the previous window; null when it has none there", true),
      previous_runs: count.("Runs behind the previous median")
    })

  flaky_test =
    Map.merge(TestIdentity.properties(), %{
      runs: count.("Runs in which it passed or failed"),
      mixed_commits: count.("Commits on which it failed in one run and passed in another"),
      retried_runs: count.("Runs in which it passed after a failed attempt in the same report"),
      last_run_id: %Schema{
        type: :string,
        format: :uuid,
        description: "The newest run in which it failed or passed on retry"
      }
    })

  job = %{
    name: %Schema{type: :string},
    median_duration_ms: median.("Median milliseconds when it passed", false),
    runs: count.("Runs behind the median"),
    previous_median_duration_ms:
      median.("The same over the previous window; null when it has none there", true),
    previous_runs: count.("Runs behind the previous median")
  }

  environment = %{
    environment: %Schema{
      type: :string,
      nullable: true,
      description: "Null for the runs that name no environment"
    },
    current: environment_window,
    previous: environment_window,
    slow_tests: list.(slow_test, "At most `limit` tests, the highest median first"),
    flaky_tests: list.(flaky_test, "At most `limit` tests, the flakiest first"),
    jobs: list.(job, "Every job with a duration in the current window, the highest median first")
  }

  OpenApiSpex.schema(%{
    title: "CiHealthResponse",
    type: :object,
    required: [:data],
    properties: %{
      data:
        object.(
          %{
            current: window.("The last `days` days"),
            previous: window.("As many days right before"),
            environments:
              list.(
                environment,
                "One entry per environment with a run in the current window, by name, null last"
              )
          },
          []
        )
    }
  })
end
