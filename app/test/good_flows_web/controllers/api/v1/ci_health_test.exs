defmodule GoodFlowsWeb.Api.V1.CiHealthTest do
  use GoodFlowsWeb.ConnCase, async: true

  import GoodFlows.CacheFixtures, only: [cache_key_fixture: 2]
  import GoodFlows.SpryFixtures, only: [project_fixture: 1]
  import GoodFlows.TestReportFixtures
  import GoodFlows.WorkflowRunFixtures, only: [minimal: 0, stored_run: 3]
  import OpenApiSpex.TestAssertions

  alias GoodFlows.CiHealth
  alias GoodFlows.WorkflowRuns
  alias GoodFlowsWeb.ApiSpec

  @layers %{"base" => "applied", "repo" => "absent", "local" => "absent"}

  setup :api_setup

  setup ctx, do: %{project: project_fixture(ctx.account)}

  # Uploads a run and returns its id. By default it is a full, clean run of `ci`
  # in `orb`, an hour old, with a commit of its own and a passed job `test`.
  defp run(ctx, opts \\ []) do
    run_id = opts[:run_id] || Ecto.UUID.generate()
    age = Keyword.get(opts, :age, 3_600)
    started_at = Keyword.get_lazy(opts, :started_at, fn -> DateTime.add(now(), -age) end)
    jobs = Keyword.get(opts, :jobs, [%{}])
    parent = opts[:parent]

    document =
      Map.merge(minimal(), %{
        "run_id" => run_id,
        "workflow" => Keyword.get(opts, :workflow, "ci"),
        "started_at" => DateTime.to_iso8601(started_at),
        "outcome" =>
          if(Enum.any?(jobs, &(&1["status"] == "failed")), do: "failed", else: "passed"),
        "results" => Enum.map(jobs, &result/1)
      })

    document =
      for {key, value} <- [
            {"environment", Keyword.get(opts, :environment, "orb")},
            {"source", source(opts)},
            {"parent_run_id", parent},
            {"caller_job", parent && "call"},
            {"execution", execution(run_id, parent, Keyword.get(opts, :scope, "full"))}
          ],
          value != nil,
          into: document,
          do: {key, value}

    document =
      if document["execution"],
        do: document,
        else:
          Map.update!(document, "results", fn all ->
            Enum.map(all, &Map.delete(&1, "executed"))
          end)

    {:ok, %{duplicate: false}} =
      WorkflowRuns.ingest(ctx.account, opts[:project] || ctx.project, nil, document)

    run_id
  end

  defp now, do: DateTime.utc_now(:second)
  defp days(days), do: days * 86_400

  defp source(opts) do
    case Keyword.get_lazy(opts, :commit, fn -> commit(System.unique_integer([:positive])) end) do
      nil -> nil
      commit -> Map.merge(%{"commit" => commit}, Map.new(Keyword.get(opts, :source, [])))
    end
  end

  defp commit(n),
    do: n |> Integer.to_string(16) |> String.downcase() |> String.pad_leading(40, "0")

  defp execution(_run_id, _parent, nil), do: nil

  defp execution(run_id, parent, scope) do
    %{
      "scope" => scope,
      "root_run_id" => parent || run_id,
      "config_mode" => "layered",
      "config_layers" => @layers
    }
  end

  defp result(job) do
    Map.merge(
      %{
        "name" => "test",
        "status" => "passed",
        "started" => true,
        "executed" => true,
        "exit_code" => 0,
        "command" => nil,
        "error" => nil,
        "duration_ms" => 1_000,
        "blocked_ms" => 0,
        "queued_ms" => 0
      },
      job
    )
  end

  defp report(ctx, run_id, tests, opts \\ []) do
    document =
      report_of_tests(run_id, opts[:job] || "test", opts[:report_id] || "r1", tests, opts)

    stored_report_fixture(ctx.account, opts[:project] || ctx.project, document)
    run_id
  end

  defp passed(name, ms), do: %{"name" => name, "duration_us" => ms * 1_000}
  defp failed(name, ms \\ 1), do: Map.put(passed(name, ms), "outcome", "failed")

  defp path(project), do: "/api/v1/projects/#{project.slug}/ci-health"

  defp read(ctx, params \\ %{}) do
    body =
      ctx.sk_conn
      |> get(path(ctx.project), Map.merge(%{"workflow" => "ci"}, params))
      |> json_response(200)

    assert_schema(body, "CiHealthResponse", ApiSpec.spec())
    body["data"]
  end

  defp only_environment(data) do
    assert [environment] = data["environments"]
    environment
  end

  defp slow(ctx, params \\ %{}),
    do: ctx |> read(params) |> only_environment() |> Map.get("slow_tests")

  defp flaky(ctx, params \\ %{}),
    do: ctx |> read(params) |> only_environment() |> Map.get("flaky_tests")

  defp jobs(ctx), do: ctx |> read() |> only_environment() |> Map.get("jobs")
  defp names(rows), do: Enum.map(rows, & &1["name"])

  # 25 names, neither in their order nor in the reverse of it.
  defp tied_names, do: for(n <- 1..25, do: <<?t, ?a + rem(n * 7, 25)>>)

  describe "scenario 1: slow tests and jobs against the previous window" do
    setup ctx do
      for {alpha, beta, job} <- [
            {100, passed("beta", 500), %{"duration_ms" => 10_000}},
            {200, passed("beta", 500), %{"duration_ms" => 20_000}},
            {400, passed("beta", 500), %{"duration_ms" => 60_000}},
            {9_000, failed("beta", 60_000), %{"duration_ms" => 90_000, "status" => "failed"}}
          ] do
        report(ctx, run(ctx, jobs: [job]), [passed("alpha", alpha), beta])
      end

      for {alpha, job} <- [{100, 10_000}, {200, 20_000}] do
        run_id = run(ctx, age: days(10), jobs: [%{"duration_ms" => job}])
        report(ctx, run_id, [passed("alpha", alpha)])
      end

      :ok
    end

    test "medians count passed executions, beside those of the previous window", ctx do
      environment = ctx |> read() |> only_environment()

      assert [beta, alpha] = environment["slow_tests"]

      assert beta == %{
               "job" => "test",
               "group" => "M",
               "path" => [],
               "name" => "beta",
               "parameter_id" => nil,
               "file" => "test/m_test.exs",
               "line" => 2,
               "median_duration_us" => 500_000,
               "runs" => 3,
               "previous_median_duration_us" => nil,
               "previous_runs" => 0
             }

      assert %{
               "name" => "alpha",
               "median_duration_us" => 300_000,
               "runs" => 4,
               "previous_median_duration_us" => 150_000,
               "previous_runs" => 2
             } = alpha

      assert environment["jobs"] == [
               %{
                 "name" => "test",
                 "median_duration_ms" => 20_000,
                 "runs" => 3,
                 "previous_median_duration_ms" => 15_000,
                 "previous_runs" => 2
               }
             ]

      assert environment["current"] == %{"runs" => 4, "runs_with_test_reports" => 4}
      assert environment["previous"] == %{"runs" => 2, "runs_with_test_reports" => 2}
    end

    test "limit cuts the tests and not the jobs", ctx do
      run(ctx, jobs: [%{"name" => "lint", "duration_ms" => 1}])
      environment = ctx |> read(%{"limit" => "1"}) |> only_environment()
      assert names(environment["slow_tests"]) == ["beta"]
      assert names(environment["jobs"]) == ["test", "lint"]
    end
  end

  describe "scenario 2: flaky tests" do
    test "are mixed on one commit or passed on retry, in one environment", ctx do
      each = fn outcome, id ->
        %{"name" => "each", "outcome" => outcome, "meta" => %{"parameter_id" => id}}
      end

      always = [each.("failed", 111), each.("passed", 222)]

      upload = fn opts, tests ->
        run_id = run(ctx, opts)
        report(ctx, run_id, tests ++ always ++ [failed("suites")], report_id: "a")
        report(ctx, run_id, [passed("suites", 1)], report_id: "b")
        run_id
      end

      same = [commit: commit(1)]
      mixed = upload.(same ++ [age: 9_000], [failed("mixed")])
      upload.(same ++ [age: 8_000], [passed("mixed", 1)])

      retried =
        upload.([commit: commit(2), age: 7_000], [failed("retried"), passed("retried", 1)])

      upload.([commit: commit(3)], [failed("fixed")])
      upload.([commit: commit(4)], [passed("fixed", 1)])
      upload.([commit: commit(5), source: [{"dirty", true}]], [failed("local")])
      upload.([commit: commit(5)], [passed("local", 1)])
      upload.([commit: commit(6)], [failed("elsewhere")])
      upload.([commit: commit(6), environment: "mac"], [passed("elsewhere", 1)])

      assert [%{"environment" => "mac"} = mac, %{"environment" => "orb"} = orb] =
               read(ctx)["environments"]

      assert mac["flaky_tests"] == []

      assert orb["flaky_tests"] == [
               %{
                 "job" => "test",
                 "group" => "M",
                 "path" => [],
                 "name" => "retried",
                 "parameter_id" => nil,
                 "file" => "test/m_test.exs",
                 "line" => 2,
                 "runs" => 1,
                 "mixed_commits" => 0,
                 "retried_runs" => 1,
                 "last_run_id" => retried
               },
               %{
                 "job" => "test",
                 "group" => "M",
                 "path" => [],
                 "name" => "mixed",
                 "parameter_id" => nil,
                 "file" => "test/m_test.exs",
                 "line" => 1,
                 "runs" => 2,
                 "mixed_commits" => 1,
                 "retried_runs" => 0,
                 "last_run_id" => mixed
               }
             ]
    end

    test "a job is part of the test, and so is each parameter set", ctx do
      for {outcome, other} <- [{"failed", "passed"}, {"passed", "failed"}] do
        run_id = run(ctx, commit: commit(1))
        # Each job always ends the same way.
        report(ctx, run_id, [failed("by job")], job: "unit")
        report(ctx, run_id, [passed("by job", 1)], job: "browser")

        report(ctx, run_id, [
          %{"name" => "p", "outcome" => outcome, "meta" => %{"parameter_id" => 1}},
          %{"name" => "p", "outcome" => other, "meta" => %{"parameter_id" => "1"}}
        ])
      end

      assert [%{"name" => "p", "mixed_commits" => 1}, %{"name" => "p", "mixed_commits" => 1}] =
               rows = flaky(ctx)

      assert rows |> Enum.map(& &1["parameter_id"]) |> Enum.sort() == [1, "1"]
    end

    test "a dirty run or one without a commit counts for a retry only", ctx do
      for opts <- [[commit: nil], [commit: commit(1), source: [{"dirty", true}]]] do
        report(ctx, run(ctx, opts), [failed("mixed"), failed("again"), passed("again", 1)])
        report(ctx, run(ctx, opts), [passed("mixed", 1)])
      end

      assert [%{"name" => "again", "mixed_commits" => 0, "retried_runs" => 2, "runs" => 2}] =
               flaky(ctx)
    end

    test "an errored test failed, and a skipped one neither failed nor passed", ctx do
      skipped = %{"name" => "a", "outcome" => "skipped", "duration_us" => nil}
      errored = %{"name" => "a", "outcome" => "errored"}

      last = report(ctx, run(ctx, commit: commit(1), age: 60), [errored])
      report(ctx, run(ctx, commit: commit(1), age: 90), [passed("a", 1)])
      report(ctx, run(ctx, commit: commit(1), age: 30), [skipped])
      report(ctx, run(ctx, commit: commit(2)), [errored, passed("a", 1)])
      report(ctx, run(ctx, commit: commit(3)), [failed("b")])
      report(ctx, run(ctx, commit: commit(3)), [Map.put(skipped, "name", "b")])

      assert [
               %{
                 "name" => "a",
                 "runs" => 3,
                 "mixed_commits" => 1,
                 "retried_runs" => 1,
                 "last_run_id" => ^last
               }
             ] = flaky(ctx)
    end

    test "one failed report of a run makes the test failed in it", ctx do
      failed = run(ctx, commit: commit(1), age: 200)
      report(ctx, failed, [failed("a")], report_id: "a")
      report(ctx, failed, [passed("a", 1)], report_id: "b")
      report(ctx, run(ctx, commit: commit(1), age: 100), [passed("a", 1)])

      assert [%{"mixed_commits" => 1, "retried_runs" => 0, "last_run_id" => ^failed}] =
               flaky(ctx)
    end

    test "a retry counts although another report of the run failed", ctx do
      run_id = run(ctx)
      report(ctx, run_id, [failed("a"), passed("a", 1)], report_id: "a")
      report(ctx, run_id, [failed("a")], report_id: "b")

      assert [%{"mixed_commits" => 0, "retried_runs" => 1, "runs" => 1}] = flaky(ctx)
    end

    test "file and line are those of the last run in which it failed", ctx do
      at = fn test, file, line -> Map.merge(test, %{"file" => file, "line" => line}) end

      report(ctx, run(ctx, commit: commit(1), age: 300), [at.(failed("a"), "old.exs", 1)])
      last = run(ctx, commit: commit(1), age: 200)
      report(ctx, last, [at.(passed("a", 1), "passed.exs", 2)], report_id: "a")
      report(ctx, last, [at.(failed("a"), "failed.exs", 3)], report_id: "b")
      report(ctx, run(ctx, commit: commit(1), age: 100), [at.(passed("a", 1), "new.exs", 4)])

      assert [%{"file" => "failed.exs", "line" => 3, "last_run_id" => ^last, "runs" => 3}] =
               flaky(ctx)

      assert [%{"file" => "new.exs", "line" => 4}] = slow(ctx)
    end

    test "are ordered by commits and retries, then the newest last run", ctx do
      twice = [failed("often"), passed("often", 1)]
      report(ctx, run(ctx, age: 500), twice)
      report(ctx, run(ctx, age: 400), twice)
      report(ctx, run(ctx, age: 300), [failed("older"), passed("older", 1)])
      report(ctx, run(ctx, age: 200), [failed("newer"), passed("newer", 1)])

      assert names(flaky(ctx)) == ["often", "newer", "older"]
      assert names(flaky(ctx, %{"limit" => "2"})) == ["often", "newer"]
    end

    test "with more mixed commits come before a newer one with fewer retries", ctx do
      for n <- 1..2 do
        report(ctx, run(ctx, commit: commit(n), age: 900), [failed("mixed")])
        report(ctx, run(ctx, commit: commit(n), age: 800), [passed("mixed", 1)])
      end

      report(ctx, run(ctx, age: 100), [failed("retried"), passed("retried", 1)])

      assert [
               %{"name" => "mixed", "mixed_commits" => 2, "retried_runs" => 0},
               %{"name" => "retried", "mixed_commits" => 0, "retried_runs" => 1}
             ] = flaky(ctx)

      assert names(flaky(ctx, %{"limit" => "1"})) == ["mixed"]
    end

    test "that tie are in the order of their names", ctx do
      tests = for name <- tied_names(), test <- [failed(name), passed(name, 1)], do: test
      report(ctx, run(ctx), tests)
      assert names(flaky(ctx, %{"limit" => "100"})) == Enum.sort(tied_names())
    end

    test "of the previous window are not listed", ctx do
      report(ctx, run(ctx, age: days(8)), [failed("a"), passed("a", 1)])
      report(ctx, run(ctx), [passed("a", 1)])
      assert flaky(ctx) == []
    end
  end

  describe "scenario 3: the runs that count" do
    setup ctx do
      report(ctx, run(ctx, source: [{"branch", "main"}]), [passed("a", 1)])
      run(ctx, source: [{"branch", "main"}])
      run(ctx, source: [{"branch", "topic"}], environment: nil)
      run(ctx, scope: "selected")
      run(ctx, scope: nil)
      run(ctx, workflow: "tooling")
      :ok
    end

    test "are full runs of the workflow, split by environment", ctx do
      data = read(ctx)

      assert %{"runs" => 3, "capped" => false} = data["current"]
      assert %{"runs" => 0, "capped" => false} = data["previous"]

      assert [
               %{
                 "environment" => "orb",
                 "current" => %{"runs" => 2, "runs_with_test_reports" => 1},
                 "previous" => %{"runs" => 0, "runs_with_test_reports" => 0}
               },
               %{
                 "environment" => nil,
                 "current" => %{"runs" => 1, "runs_with_test_reports" => 0},
                 "slow_tests" => [],
                 "flaky_tests" => [],
                 "jobs" => [%{"name" => "test"}]
               }
             ] = data["environments"]
    end

    test "can be filtered by branch and environment", ctx do
      environments = fn params ->
        Enum.map(read(ctx, params)["environments"], & &1["environment"])
      end

      assert environments.(%{"branch" => "topic"}) == [nil]
      assert environments.(%{"environment" => "orb"}) == ["orb"]
      assert environments.(%{"environment" => "ORB"}) == []

      assert %{"current" => %{"runs" => 0}, "environments" => []} =
               read(ctx, %{"workflow" => "missing"})
    end

    test "are the newest 100 of each window", ctx do
      for age <- 1..101, do: stored(ctx, 10_000 + age)
      stored(ctx, days(10))

      data = read(ctx)
      assert %{"runs" => 100, "capped" => true} = data["current"]
      assert %{"runs" => 1, "capped" => false} = data["previous"]

      # The newest run counts, the oldest does not.
      report(ctx, stored(ctx, 5), [passed("newest", 3_600_000)])
      report(ctx, stored(ctx, days(6)), [passed("oldest", 7_200_000)])
      assert [%{"name" => "newest"} | _] = tests = slow(ctx, %{"environment" => "orb"})
      refute "oldest" in names(tests)
    end

    test "are 100 of one environment too, in both windows and every list", ctx do
      for first <- [10_000, days(10)] do
        for age <- 1..99, do: stored(ctx, first + age, %{workflow: "capped"})
        # The 100th and the 101st newest of the window.
        for {age, name} <- [{200, "last in"}, {300, "first out"}] do
          run_id =
            run(ctx,
              age: first + age,
              workflow: "capped",
              jobs: [%{"name" => name}]
            )

          report(ctx, run_id, [failed(name), passed(name, 1)])
        end
      end

      data = read(ctx, %{"workflow" => "capped"})
      assert %{"runs" => 100, "capped" => true} = data["current"]
      assert %{"runs" => 100, "capped" => true} = data["previous"]

      environment = only_environment(data)
      assert environment["current"] == %{"runs" => 100, "runs_with_test_reports" => 1}
      assert environment["previous"] == %{"runs" => 100, "runs_with_test_reports" => 1}

      for list <- ["slow_tests", "flaky_tests", "jobs"],
          do: assert(names(environment[list]) == ["last in"])
    end
  end

  defp stored(ctx, age, attrs \\ %{}) do
    run_id = Ecto.UUID.generate()

    defaults = %{
      run_id: run_id,
      environment: "orb",
      execution_scope: "full",
      started_at: DateTime.add(now(), -age)
    }

    stored_run(ctx.account, ctx.project, Map.merge(defaults, attrs))
    run_id
  end

  test "exactly 100 runs are not capped", ctx do
    for age <- 1..100, do: stored(ctx, age)
    assert %{"runs" => 100, "capped" => false} = read(ctx)["current"]
  end

  test "the windows meet, and a run on the boundary counts in one of them", ctx do
    now = ~U[2026-12-30 12:00:00Z]

    for seconds <- [0, days(2), days(4)],
        do: run(ctx, started_at: DateTime.add(now, -seconds))

    run(ctx, started_at: DateTime.add(now, 1))

    {:ok, health} =
      CiHealth.read(ctx.account, ctx.project, %{"workflow" => "ci", "days" => "2"}, now)

    assert health.current.from == ~U[2026-12-28 12:00:00Z]
    assert health.current.to == now
    assert health.previous.from == ~U[2026-12-26 12:00:00Z]
    assert health.previous.to == health.current.from
    assert {health.current.runs, health.previous.runs} == {1, 1}
  end

  test "days sets the length of both windows, 7 by default", ctx do
    for age <- [6, 8, 13, 15, 29, 31], do: run(ctx, age: days(age))

    for {params, days, runs} <- [
          {%{}, 7, {1, 2}},
          {%{"days" => "1"}, 1, {0, 0}},
          {%{"days" => "30"}, 30, {5, 1}}
        ] do
      data = read(ctx, params)
      assert {data["current"]["runs"], data["previous"]["runs"]} == runs

      for window <- [data["current"], data["previous"]] do
        {:ok, from, 0} = DateTime.from_iso8601(window["from"])
        {:ok, to, 0} = DateTime.from_iso8601(window["to"])
        assert DateTime.diff(to, from) == days(days)
      end

      assert data["previous"]["to"] == data["current"]["from"]
    end
  end

  test "an environment only the previous window has is not listed", ctx do
    run(ctx, age: days(8), environment: "mac")
    assert %{"previous" => %{"runs" => 1}, "environments" => []} = read(ctx)
  end

  test "each environment has its own medians and limit", ctx do
    for {environment, ms} <- [{"b", 100}, {"a", 300}, {nil, 500}] do
      run_id = run(ctx, environment: environment, jobs: [%{"duration_ms" => ms}])
      report(ctx, run_id, [passed("x", ms), passed("y", ms + 1)])

      previous =
        run(ctx, age: days(8), environment: environment, jobs: [%{"duration_ms" => ms * 2}])

      report(ctx, previous, [passed("y", ms * 2)])
    end

    for {environment, ms} <-
          Enum.zip(read(ctx, %{"limit" => "1"})["environments"], [300, 100, 500]) do
      median = (ms + 1) * 1_000
      previous = ms * 2_000

      assert [
               %{
                 "name" => "y",
                 "median_duration_us" => ^median,
                 "previous_median_duration_us" => ^previous,
                 "runs" => 1,
                 "previous_runs" => 1
               }
             ] = environment["slow_tests"]

      assert [%{"median_duration_ms" => ^ms}] = environment["jobs"]
    end
  end

  test "failed and called runs count", ctx do
    run(ctx, jobs: [%{"status" => "failed"}])
    run(ctx, parent: Ecto.UUID.generate())
    assert read(ctx)["current"]["runs"] == 2
  end

  describe "slow tests" do
    test "count the last execution of each report, when it passed in a known time", ctx do
      report(ctx, run(ctx, age: 400), [passed("a", 900), passed("a", 100)])
      report(ctx, run(ctx, age: 300), [passed("a", 900), failed("a", 900)])
      report(ctx, run(ctx, age: 200), [%{"name" => "a", "duration_us" => nil}])

      # Two reports of one run, one of them cut off, are two values of one run.
      run_id = run(ctx, age: 100)
      report(ctx, run_id, [passed("a", 200)], report_id: "r1", partition: "1")
      report(ctx, run_id, [passed("a", 601)], report_id: "r2", partition: "2", complete: false)

      assert [%{"median_duration_us" => 200_000, "runs" => 2}] = slow(ctx)
    end

    test "have the file and line of the last execution in the report", ctx do
      first = Map.merge(passed("a", 1), %{"file" => "first.exs", "line" => 1})
      last = Map.merge(passed("a", 1), %{"file" => "last.exs", "line" => 2})
      report(ctx, run(ctx), [first, last])

      assert [%{"file" => "last.exs", "line" => 2}] = slow(ctx)
    end

    test "count the previous window by the same rules", ctx do
      report(ctx, run(ctx), [passed("a", 1)])
      report(ctx, run(ctx, age: days(8)), [failed("a", 9_000)])
      report(ctx, run(ctx, age: days(9)), [passed("a", 900), passed("a", 100)])

      run_id = run(ctx, age: days(10))
      report(ctx, run_id, [passed("a", 200)], report_id: "r1")
      report(ctx, run_id, [passed("a", 600)], report_id: "r2")

      assert [%{"previous_median_duration_us" => 200_000, "previous_runs" => 2}] = slow(ctx)
    end

    test "round the mean of the middle two", ctx do
      for us <- [1, 2, 4, 9_000],
          do: report(ctx, run(ctx), [%{"name" => "a", "duration_us" => us}])

      report(ctx, run(ctx), [%{"name" => "b", "duration_us" => 2}])
      report(ctx, run(ctx), [%{"name" => "b", "duration_us" => 3}])

      assert [
               %{"name" => "a", "median_duration_us" => 3},
               %{"name" => "b", "median_duration_us" => 3}
             ] =
               slow(ctx)
    end

    test "are told apart by job, group, path and parameter set", ctx do
      tests = [
        %{"name" => "n", "group" => "G", "duration_us" => 9},
        %{"name" => "n", "path" => ["d"], "duration_us" => 8},
        %{"name" => "n", "meta" => %{"parameter_id" => 7}, "duration_us" => 7},
        %{"name" => "n", "meta" => %{"parameter_id" => nil}, "duration_us" => 6}
      ]

      report(ctx, run(ctx), tests)
      report(ctx, run(ctx), [%{"name" => "n", "duration_us" => 6}])
      report(ctx, run(ctx), [%{"name" => "n", "duration_us" => 5}], job: " ")

      assert Enum.map(slow(ctx), fn row ->
               {row["job"], row["group"], row["path"], row["parameter_id"],
                row["median_duration_us"], row["runs"]}
             end) == [
               {"test", "G", [], nil, 9, 1},
               {"test", "M", ["d"], nil, 8, 1},
               {"test", "M", [], 7, 7, 1},
               {"test", "M", [], nil, 6, 2},
               {" ", "M", [], nil, 5, 1}
             ]
    end

    test "are 20 without a limit, in the order of their names when they tie", ctx do
      report(ctx, run(ctx), Enum.map(tied_names(), &passed(&1, 1)))
      sorted = Enum.sort(tied_names())
      assert names(slow(ctx)) == Enum.take(sorted, 20)
      assert names(slow(ctx, %{"limit" => "100"})) == sorted
    end
  end

  describe "jobs" do
    test "take the longest partition when all are there, passed and executed", ctx do
      part = fn index, count, ms, more ->
        Map.merge(
          %{"partition" => %{"index" => index, "count" => count}, "duration_ms" => ms},
          more
        )
      end

      run(ctx, jobs: [part.(1, 2, 10, %{}), part.(2, 2, 30, %{})])
      run(ctx, jobs: [part.(1, 2, 700, %{})])
      run(ctx, jobs: [part.(1, 2, 800, %{}), part.(2, 2, 900, %{"status" => "failed"})])
      run(ctx, jobs: [part.(1, 2, 800, %{}), part.(2, 2, 900, %{"executed" => false})])
      run(ctx, jobs: [part.(1, 3, 800, %{}), part.(3, 3, 900, %{})])

      assert [%{"median_duration_ms" => 30, "runs" => 1}] = jobs(ctx)
    end

    test "are ordered by median, and one without a duration now is left out", ctx do
      skipped = %{
        "name" => "gone",
        "status" => "skipped",
        "executed" => false,
        "started" => false
      }

      run(ctx,
        jobs: [
          %{"name" => "a", "duration_ms" => 1},
          %{"name" => "b", "duration_ms" => 2},
          skipped
        ]
      )

      run(ctx, jobs: [%{"name" => "gone"}], age: days(8))

      assert [
               %{"name" => "b", "previous_median_duration_ms" => nil, "previous_runs" => 0},
               %{"name" => "a"}
             ] = jobs(ctx)
    end
  end

  test "a run id shared by projects and accounts reads only its own rows", ctx do
    sibling = project_fixture(ctx.account)
    foreign = project_fixture(ctx.other_account)
    run_id = Ecto.UUID.generate()

    for {conn, account, project, name} <- [
          {ctx.sk_conn, ctx.account, ctx.project, "own"},
          {ctx.sk_conn, ctx.account, sibling, "sibling"},
          {ctx.other_conn, ctx.other_account, foreign, "foreign"}
        ] do
      owner = %{ctx | account: account, project: project, sk_conn: conn}
      run(owner, run_id: run_id, jobs: [%{"name" => name}])
      report(owner, run_id, [failed(name), passed(name, 1)])
    end

    for {conn, project, name} <- [
          {ctx.sk_conn, ctx.project, "own"},
          {ctx.sk_conn, sibling, "sibling"},
          {ctx.other_conn, foreign, "foreign"}
        ] do
      environment = %{ctx | project: project, sk_conn: conn} |> read() |> only_environment()

      for list <- ["slow_tests", "flaky_tests", "jobs"],
          do: assert(names(environment[list]) == [name])
    end
  end

  describe "scenario 4: refusals" do
    test "a public or cache key is 403 and no key is 401", ctx do
      report(ctx, run(ctx), [passed("alpha", 1)])
      {_key, token} = cache_key_fixture(ctx.account, ctx.project)

      for {conn, status} <- [{ctx.pk_conn, 403}, {api_conn(token), 403}, {build_conn(), 401}] do
        body = conn |> get(path(ctx.project), %{"workflow" => "ci"}) |> json_response(status)
        refute inspect(body) =~ "alpha"
        if status == 403, do: assert(body["errors"]["detail"] =~ "sk_")
      end
    end

    test "a value that breaks its rule is 422 on its parameter", ctx do
      for {key, values} <- %{
            "workflow" => [nil, "", " ", ["ci"], "a\nb", "a\u0085b", String.duplicate("a", 65)],
            "environment" => ["", " ", "a\nb", "a\u0085b", String.duplicate("a", 65)],
            "branch" => ["", "a\nb", "a\u0085b", String.duplicate("a", 257)],
            "days" => ["0", "31", "", "week", "1.5"],
            "limit" => ["0", "101", "", "ten"]
          },
          value <- values do
        params = %{"workflow" => "ci"} |> Map.put(key, value) |> Map.reject(&(elem(&1, 1) == nil))
        errors = ctx.sk_conn |> get(path(ctx.project), params) |> json_response(422)
        assert %{"errors" => %{^key => [message]} = all} = errors
        assert map_size(all) == 1, "#{key}=#{inspect(value)}"
        assert message =~ "must be" or message =~ "is required"
      end

      assert read(ctx, %{"days" => "30", "limit" => "100", "nope" => "1"})["environments"] == []
    end

    test "an answer of more than 4 MiB is 422 on limit", ctx do
      # Each row takes about 128 kB, so 2 environments of 20 pass the limit. In
      # characters they take half of that, which would not.
      path = List.duplicate(String.duplicate("é", 2_000), 32)

      for environment <- ["orb", "mac"] do
        tests = for n <- 1..20, do: Map.put(passed("t#{n}", 1), "path", path)
        report(ctx, run(ctx, environment: environment), tests)
      end

      assert_too_large(ctx, %{})
      assert length(slow(ctx, %{"environment" => "orb"})) == 20

      assert [%{"slow_tests" => [_, _]}, %{"slow_tests" => [_, _]}] =
               read(ctx, %{"limit" => "2"})["environments"]
    end

    test "an answer just under 4 MiB is 200", ctx do
      # 32 rows of about 128 kB take 4.1 MB, and 33 pass the limit.
      path = List.duplicate(String.duplicate("p", 4_000), 32)
      tests = for n <- 1..33, do: Map.put(passed("t#{n}", 1), "path", path)
      report(ctx, run(ctx), tests)

      assert length(slow(ctx, %{"limit" => "32"})) == 32
      assert_too_large(ctx, %{"limit" => "33"})
    end

    test "flaky tests count towards the 4 MiB", ctx do
      path = List.duplicate(String.duplicate("p", 4_000), 32)

      # Without a duration none is a slow test.
      tests =
        for n <- 1..40, outcome <- ["failed", "passed"] do
          %{"name" => "t#{n}", "outcome" => outcome, "duration_us" => nil, "path" => path}
        end

      report(ctx, run(ctx), tests)
      assert_too_large(ctx, %{"limit" => "40"})
      assert [_] = flaky(ctx, %{"limit" => "1"})
    end

    test "jobs count towards the 4 MiB", ctx do
      jobs = for n <- 1..40_000, do: result(%{"name" => "job #{n}"})
      stored(ctx, 60, %{payload: %{"results" => jobs}})
      assert_too_large(ctx, %{"limit" => "1"})
    end

    defp assert_too_large(ctx, params) do
      params = Map.put(params, "workflow", "ci")
      errors = ctx.sk_conn |> get(path(ctx.project), params) |> json_response(422)
      assert %{"errors" => %{"limit" => [message]}} = errors
      assert message =~ "lower limit"
      assert message =~ "one environment"
    end

    test "a project the account does not have is 404", ctx do
      foreign = project_fixture(ctx.other_account)
      conn = get(ctx.sk_conn, path(foreign), %{"workflow" => "ci"})
      assert json_response(conn, 404)["errors"]["detail"] =~ "GET /api/v1/projects"
    end

    test "a slug that breaks the slug rule is 422 on project", ctx do
      conn = get(ctx.sk_conn, "/api/v1/projects/Bad_Slug/ci-health", %{"workflow" => "ci"})
      assert %{"errors" => %{"project" => [_]}} = json_response(conn, 422)
    end
  end

  describe "summaries of the reports" do
    # Every kind of test the answer tells apart, in both windows. Returns the
    # server ids of the reports.
    setup ctx do
      odd = %{
        "name" => ~S(quotes " and \ é 測試),
        "group" => "Gruppe \"ä\"",
        "path" => ["\t", ~S(a\b), "ü"]
      }

      sets =
        for id <- [111, "111", true], do: %{"name" => "set", "meta" => %{"parameter_id" => id}}

      shared = [failed: 5_000, passed: 7_000]

      runs =
        for {{outcome, ms}, age} <- Enum.with_index(shared ++ shared) do
          tests = [
            passed("steady", ms),
            Map.merge(passed("moves", 3), %{"file" => "f#{age}.exs", "line" => age + 10}),
            Map.put(passed("mixed", ms), "outcome", to_string(outcome)),
            failed("retried"),
            passed("retried", ms),
            %{"name" => "skipped", "outcome" => "skipped", "duration_us" => nil},
            Map.merge(passed("x", ms + age), odd)
            | sets
          ]

          run_id = run(ctx, age: 3_600 + age * days(3), commit: commit(1))
          {run_id, tests, age}
        end

      ids =
        for {run_id, tests, age} <- runs, report_id <- ["r1", "r2"] do
          document =
            report_of_tests(run_id, "test", report_id, tests,
              complete: {age, report_id} != {0, "r2"}
            )

          stored_report_fixture(ctx.account, ctx.project, document).id
        end

      mac = run(ctx, environment: "mac")
      report(ctx, mac, [passed("steady", 1)])
      report(ctx, run(ctx), [])

      %{ids: ids}
    end

    test "do not change the answer when all, some or none are there", ctx do
      %{"environments" => [mac, orb]} = with_all = read(ctx, %{"limit" => "100"})
      assert [%{"name" => "steady", "median_duration_us" => 1_000}] = mac["slow_tests"]

      assert %{
               "path" => ["\t", ~S(a\b), "ü"],
               "group" => "Gruppe \"ä\"",
               "runs" => 3,
               "previous_runs" => 1
             } = Enum.find(orb["slow_tests"], &(&1["name"] == ~S(quotes " and \ é 測試)))

      sets = for %{"name" => "set"} = row <- orb["slow_tests"], do: row["parameter_id"]
      assert Enum.sort(sets) == Enum.sort([111, "111", true])

      assert %{"file" => "f0.exs", "line" => 10} =
               Enum.find(orb["slow_tests"], &(&1["name"] == "moves"))

      assert %{"retried" => 3, "mixed" => 0} =
               Map.new(orb["flaky_tests"], &{&1["name"], &1["retried_runs"]})

      assert map_size(summaries()) == 10
      delete_summaries(Enum.take_every(ctx.ids, 3))
      assert read(ctx, %{"limit" => "100"})["environments"] == with_all["environments"]

      delete_summaries()
      assert read(ctx, %{"limit" => "100"})["environments"] == with_all["environments"]

      assert GoodFlows.Release.backfill_report_summaries() == :ok
      assert read(ctx, %{"limit" => "100"})["environments"] == with_all["environments"]
    end

    test "are enough: with them no report is read", ctx do
      expected = read(ctx)["environments"]
      Enum.each(ctx.ids, &damage_report/1)
      assert read(ctx)["environments"] == expected
    end

    test "are needed for a damaged report, or the read fails", ctx do
      [id | _] = ctx.ids

      for damage <- [&damage_report/1, &remove_records/1] do
        damage.(id)
        delete_summaries([id])

        ExUnit.CaptureLog.capture_log(fn ->
          assert_error_sent 500, fn ->
            get(ctx.sk_conn, path(ctx.project), %{"workflow" => "ci"})
          end
        end)
      end
    end

    defp remove_records(id) do
      GoodFlows.Repo.query!("UPDATE test_reports SET payload = '{}' WHERE id = $1", [
        Ecto.UUID.dump!(id)
      ])
    end
  end
end
