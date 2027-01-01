defmodule GoodFlowsWeb.Api.V1.RunTestsTest do
  use GoodFlowsWeb.ConnCase, async: true

  import GoodFlows.CacheFixtures, only: [cache_key_fixture: 2]
  import GoodFlows.SpryFixtures, only: [project_fixture: 1]
  import GoodFlows.TestReportFixtures
  import GoodFlows.WorkflowRunFixtures, only: [stored_run: 3]
  import OpenApiSpex.TestAssertions

  alias GoodFlowsWeb.ApiSpec

  setup :api_setup

  setup ctx do
    project = project_fixture(ctx.account)
    %{project: project, run_id: new_run(ctx.account, project)}
  end

  defp new_run(account, project) do
    run_id = Ecto.UUID.generate()
    stored_run(account, project, %{run_id: run_id})
    run_id
  end

  defp store(ctx, document), do: stored_report_fixture(ctx.account, ctx.project, document)

  # The reports of qa-scenarios.md: two partitions of `unit`, one cut-off `browser`.
  defp store_reports(ctx) do
    unit_1 = [
      %{"name" => "alpha", "duration_us" => 100_000},
      %{"name" => "beta", "duration_us" => 900_000},
      %{"name" => "gamma", "outcome" => "skipped", "duration_us" => nil}
    ]

    unit_2 = [
      %{"name" => "delta", "outcome" => "failed", "duration_us" => 50_000, "file" => "old.exs"},
      %{"name" => "delta", "duration_us" => 300_000, "file" => "new.exs", "line" => 4}
    ]

    browser = [
      %{"name" => "epsilon", "outcome" => "errored", "duration_us" => 2_000_000},
      %{"name" => "alpha", "duration_us" => 400_000}
    ]

    store(ctx, report_of_tests(ctx.run_id, "unit", "unit-1", unit_1, partition: "1"))
    store(ctx, report_of_tests(ctx.run_id, "unit", "unit-2", unit_2, partition: "2"))
    store(ctx, report_of_tests(ctx.run_id, "browser", "browser-1", browser, complete: false))
    :ok
  end

  defp tests_path(slug, run_id), do: "/api/v1/projects/#{slug}/workflow-runs/#{run_id}/tests"

  defp fetch(ctx, params, run_id),
    do: get(ctx.sk_conn, tests_path(ctx.project.slug, run_id || ctx.run_id), params)

  defp read(ctx, params \\ %{}, run_id \\ nil) do
    body = ctx |> fetch(params, run_id) |> json_response(200)
    assert_schema(body, "RunTestListResponse", ApiSpec.spec())
    body
  end

  defp read_pages(ctx, params) do
    Enum.to_list(
      Stream.unfold(params, fn
        nil ->
          nil

        params ->
          body = read(ctx, params)
          cursor = body["next_cursor"]
          {body, cursor && Map.put(params, "cursor", cursor)}
      end)
    )
  end

  defp names(body), do: Enum.map(body["data"], &{&1["job"], &1["name"]})

  defp error_keys(ctx, params, run_id \\ nil),
    do: ctx |> fetch(params, run_id) |> json_response(422) |> Map.fetch!("errors") |> Map.keys()

  describe "reading" do
    setup :store_reports

    test "slowest lists the tests of every report, longest first and nulls last", ctx do
      body = read(ctx, %{"sort" => "slowest"})

      assert body["counts"]["all"] == 6

      assert names(body) == [
               {"browser", "epsilon"},
               {"unit", "beta"},
               {"browser", "alpha"},
               {"unit", "delta"},
               {"unit", "alpha"},
               {"unit", "gamma"}
             ]

      assert body["next_cursor"] == nil

      assert Enum.at(body["data"], 1) == %{
               "job" => "unit",
               "partition" => "1",
               "report_id" => "unit-1",
               "group" => "M",
               "path" => [],
               "name" => "beta",
               "parameter_id" => nil,
               "file" => "test/m_test.exs",
               "line" => 2,
               "outcome" => "passed",
               "duration_us" => 900_000,
               "retried" => false,
               "attempts" => [%{"outcome" => "passed", "duration_us" => 900_000}]
             }

      assert %{"duration_us" => nil, "outcome" => "skipped"} = List.last(body["data"])
    end

    test "the default order is job, report, then first finish", ctx do
      assert names(read(ctx)) == [
               {"browser", "epsilon"},
               {"browser", "alpha"},
               {"unit", "alpha"},
               {"unit", "beta"},
               {"unit", "gamma"},
               {"unit", "delta"}
             ]
    end

    test "job, search and outcome combine, and search ignores case", ctx do
      params = %{"sort" => "slowest", "job" => "unit", "search" => "ALPHA"}
      body = read(ctx, params)

      assert [%{"job" => "unit", "name" => "alpha", "duration_us" => 100_000}] = body["data"]
      assert body["counts"]["all"] == 1
      assert read(ctx, Map.put(params, "outcome", "failed"))["data"] == []
      assert length(body["reports"]) == 3
    end

    test "failed includes errored tests, and totals and reports ignore the outcome", ctx do
      body = read(ctx, %{"outcome" => "failed"})

      assert names(body) == [{"browser", "epsilon"}]

      assert body["counts"] ==
               %{"all" => 6, "failed" => 1, "passed" => 4, "skipped" => 1, "retried" => 1}

      assert Enum.map(body["reports"], &{&1["report_id"], &1["status"]}) ==
               [{"browser-1", "incomplete"}, {"unit-1", "complete"}, {"unit-2", "complete"}]

      run =
        ctx.sk_conn
        |> get(String.trim_trailing(tests_path(ctx.project.slug, ctx.run_id), "/tests"))

      assert body["reports"] == json_response(run, 200)["data"]["test_reports"]
    end

    test "a retried test is its last attempt, with every attempt", ctx do
      assert [test] = read(ctx, %{"outcome" => "retried"})["data"]

      assert %{
               "name" => "delta",
               "outcome" => "passed",
               "duration_us" => 300_000,
               "file" => "new.exs",
               "line" => 4,
               "retried" => true,
               "attempts" => [
                 %{"outcome" => "failed", "duration_us" => 50_000},
                 %{"outcome" => "passed", "duration_us" => 300_000}
               ]
             } = test

      assert names(read(ctx, %{"outcome" => "skipped"})) == [{"unit", "gamma"}]
      assert length(read(ctx, %{"outcome" => "passed"})["data"]) == 4
    end

    test "a value that breaks its rule is 422 on its parameter", ctx do
      for {key, values} <- %{
            "outcome" => ["flaky", "", " ", ["failed"]],
            "sort" => ["fastest", ""],
            "search" => [
              "",
              "  ",
              "\u00A0",
              "\u3000",
              "a\0b",
              String.duplicate("a", 1_025),
              String.duplicate("é", 513)
            ],
            "job" => [
              "",
              " ",
              "\u00A0",
              "\u3000",
              "a\nb",
              "a\u0085b",
              String.duplicate("a", 65),
              String.duplicate("é", 33)
            ],
            "limit" => ["0", "201", "", "ten", "1.5"],
            "cursor" => ["", "nope", Base.url_encode64("[]")]
          },
          value <- values do
        assert error_keys(ctx, %{key => value}) == [key], "#{key}=#{inspect(value)}"
      end

      assert read(ctx, %{"search" => String.duplicate("é", 512)})["data"] == []
      assert length(read(ctx, %{"nope" => "1"})["data"]) == 6
    end

    test "an error says what to send", ctx do
      sorts = "must be one of order, slowest"
      outcomes = "must be one of all, failed, passed, skipped, retried"
      limit = "must be an integer from 1 to 200"

      for {key, value, message} <- [
            {"limit", "ten", limit},
            {"limit", "0", limit},
            {"limit", "201", limit},
            {"outcome", ["a"], outcomes},
            {"outcome", "flaky", outcomes},
            {"sort", ["a"], sorts},
            {"sort", "fastest", sorts}
          ] do
        errors = ctx |> fetch(%{key => value}, nil) |> json_response(422)
        assert errors == %{"errors" => %{key => [message]}}
      end

      for value <- [" ", ["a"]] do
        %{"errors" => %{"job" => [message]}} =
          ctx |> fetch(%{"job" => value}, nil) |> json_response(422)

        assert message =~ "1 to 64 bytes"
        assert message =~ "not only whitespace"
        assert message =~ "control characters"
      end
    end

    test "a cursor whose position was changed is 422", ctx do
      cursor = read(ctx, %{"limit" => "1"})["next_cursor"]
      position = cursor |> Base.url_decode64!(padding: false) |> Jason.decode!()
      assert [_scope, _duration, "browser", "browser-1", _index] = position

      encode = &(&1 |> Jason.encode!() |> Base.url_encode64(padding: false))
      assert length(read(ctx, %{"cursor" => encode.(position)})["data"]) == 5

      for {index, values} <- %{
            1 => ["1", 1.5, -2, nil, 10 ** 30],
            2 => ["", "a\nb", String.duplicate("a", 65), 1, nil],
            3 => ["", "a b", String.duplicate("a", 129), 1, nil],
            4 => ["1", 0, 1.5, nil, 10 ** 30]
          },
          value <- values do
        changed = encode.(List.replace_at(position, index, value))
        assert error_keys(ctx, %{"cursor" => changed}) == ["cursor"], inspect({index, value})
      end
    end

    test "paging returns each test once while a new report arrives", ctx do
      page = read(ctx, %{"sort" => "slowest", "limit" => "2"})
      assert names(page) == [{"browser", "epsilon"}, {"unit", "beta"}]

      store(
        ctx,
        report_of_tests(ctx.run_id, "unit", "unit-0", [
          %{"name" => "zeta", "duration_us" => 5_000_000}
        ])
      )

      second = read(ctx, %{"sort" => "slowest", "limit" => "2", "cursor" => page["next_cursor"]})

      third =
        read(ctx, %{"sort" => "slowest", "limit" => "2", "cursor" => second["next_cursor"]})

      assert names(second) == [{"browser", "alpha"}, {"unit", "delta"}]
      assert names(third) == [{"unit", "alpha"}, {"unit", "gamma"}]
      assert third["next_cursor"] == nil
      assert third["counts"]["all"] == 7
    end

    test "a cursor belongs to its run and sort, and other filters go on from it", ctx do
      cursor = read(ctx, %{"sort" => "slowest", "limit" => "2"})["next_cursor"]
      other_run = new_run(ctx.account, ctx.project)

      assert error_keys(ctx, %{"cursor" => cursor}) == ["cursor"]
      assert error_keys(ctx, %{"sort" => "slowest", "cursor" => cursor}, other_run) == ["cursor"]

      filtered = read(ctx, %{"sort" => "slowest", "cursor" => cursor, "job" => "unit"})
      assert names(filtered) == [{"unit", "delta"}, {"unit", "alpha"}, {"unit", "gamma"}]
    end

    test "a public or cache key is 403 and no key is 401, without test names", ctx do
      {_key, token} = cache_key_fixture(ctx.account, ctx.project)
      path = tests_path(ctx.project.slug, ctx.run_id)

      for {conn, status} <- [
            {ctx.pk_conn, 403},
            {api_conn(token), 403},
            {build_conn(), 401}
          ] do
        body = conn |> get(path) |> json_response(status)
        refute inspect(body) =~ "alpha"
        if status == 403, do: assert(body["errors"]["detail"] =~ "sk_")
      end
    end

    test "an unknown project names its slug and the project list", ctx do
      conn = get(ctx.sk_conn, tests_path("no-such-project", ctx.run_id))
      detail = json_response(conn, 404)["errors"]["detail"]

      assert detail =~ "no-such-project"
      assert detail =~ "GET /api/v1/projects"
    end

    test "a run of another project or account, or in upper case, is 404", ctx do
      other_project = project_fixture(ctx.account)
      foreign = project_fixture(ctx.other_account)

      for {conn, path} <- [
            {ctx.sk_conn, tests_path(other_project.slug, ctx.run_id)},
            {ctx.sk_conn, tests_path(ctx.project.slug, String.upcase(ctx.run_id))},
            {ctx.sk_conn, tests_path("no-such-project", ctx.run_id)},
            {ctx.sk_conn, tests_path(foreign.slug, ctx.run_id)},
            {ctx.other_conn, tests_path(ctx.project.slug, ctx.run_id)}
          ] do
        refute conn |> get(path) |> json_response(404) |> inspect() =~ "alpha"
      end

      conn = get(ctx.sk_conn, tests_path("Bad-Slug", ctx.run_id))
      assert Map.keys(json_response(conn, 422)["errors"]) == ["project"]
    end
  end

  test "one run id in several projects and accounts reads only its own reports", ctx do
    sibling = project_fixture(ctx.account)
    foreign = project_fixture(ctx.other_account)

    owners = [
      {ctx.sk_conn, ctx.account, ctx.project, "own"},
      {ctx.sk_conn, ctx.account, sibling, "sibling"},
      {ctx.other_conn, ctx.other_account, foreign, "foreign"}
    ]

    stored_run(ctx.account, sibling, %{run_id: ctx.run_id})
    stored_run(ctx.other_account, foreign, %{run_id: ctx.run_id})

    for {_conn, account, project, name} <- owners do
      document = report_of_tests(ctx.run_id, "unit", "#{name}-report", [%{"name" => name}])
      stored_report_fixture(account, project, document)
    end

    for {conn, _account, project, name} <- owners do
      body = conn |> get(tests_path(project.slug, ctx.run_id)) |> json_response(200)

      assert names(body) == [{"unit", name}]
      assert body["counts"]["all"] == 1
      assert Enum.map(body["reports"], & &1["report_id"]) == ["#{name}-report"]
    end
  end

  test "a test that passed after an errored attempt is retried", ctx do
    store(
      ctx,
      report_of_tests(ctx.run_id, "unit", "r1", [
        %{"name" => "a", "outcome" => "errored"},
        %{"name" => "a"}
      ])
    )

    body = read(ctx, %{"outcome" => "retried"})
    assert [%{"name" => "a", "outcome" => "passed", "retried" => true}] = body["data"]
    assert %{"all" => 1, "passed" => 1, "failed" => 0, "retried" => 1} = body["counts"]
  end

  test "a page holds 50 tests without a limit", ctx do
    store(
      ctx,
      report_of_tests(ctx.run_id, "unit", "r1", for(n <- 1..51, do: %{"name" => "#{n}"}))
    )

    page = read(ctx)
    assert length(page["data"]) == 50
    assert [%{"name" => "51"}] = read(ctx, %{"cursor" => page["next_cursor"]})["data"]
  end

  test "pages go on from a test of a job named with only whitespace", ctx do
    for job <- [" ", "unit"] do
      tests = [%{"name" => "a", "duration_us" => 2}, %{"name" => "b"}]
      store(ctx, report_of_tests(ctx.run_id, job, "r1", tests))
    end

    for {sort, expected} <- [
          {"order", [{" ", "a"}, {" ", "b"}, {"unit", "a"}, {"unit", "b"}]},
          {"slowest", [{" ", "a"}, {"unit", "a"}, {" ", "b"}, {"unit", "b"}]}
        ] do
      assert ctx |> read_pages(%{"sort" => sort, "limit" => "1"}) |> Enum.flat_map(&names/1) ==
               expected
    end
  end

  test "ties of slowest page in the default order", ctx do
    tests = for name <- ~w(c a b), do: %{"name" => name, "duration_us" => 7}
    nulls = for name <- ~w(z y), do: %{"name" => name, "duration_us" => nil}
    store(ctx, report_of_tests(ctx.run_id, "unit", "r2", tests ++ nulls))
    store(ctx, report_of_tests(ctx.run_id, "unit", "r1", tests ++ nulls))

    for {sort, expected} <- [
          {"slowest", ~w(c a b c a b z y z y)},
          {"order", ~w(c a b z y c a b z y)}
        ] do
      pages = read_pages(ctx, %{"sort" => sort, "limit" => "1"})
      assert for(page <- pages, test <- page["data"], do: test["name"]) == expected
    end
  end

  test "search matches group, path and name joined, without wildcards", ctx do
    store(
      ctx,
      report_of_tests(ctx.run_id, "unit", "r1", [
        %{"group" => "Éa", "path" => ["outer", "inner"], "name" => "works 100%"},
        %{"group" => "Éa", "name" => "plain"}
      ])
    )

    assert names(read(ctx, %{"search" => "éa › OUTER › inner › works"})) ==
             [{"unit", "works 100%"}]

    assert names(read(ctx, %{"search" => "éa › plain"})) == [{"unit", "plain"}]
    assert names(read(ctx, %{"search" => "%"})) == [{"unit", "works 100%"}]
  end

  test "a stored run without reports is empty", ctx do
    assert read(ctx) == %{
             "data" => [],
             "next_cursor" => nil,
             "reports" => [],
             "counts" =>
               Map.new(~w(all failed passed skipped retried), fn outcome -> {outcome, 0} end)
           }
  end

  test "a run only reports name is 404", ctx do
    run_id = Ecto.UUID.generate()
    store(ctx, report_of_tests(run_id, "unit", "r1", [%{"name" => "orphan"}]))

    refute ctx |> fetch(%{}, run_id) |> json_response(404) |> inspect() =~ "orphan"
  end

  test "each parameter set is its own test", ctx do
    store(
      ctx,
      report_of_tests(ctx.run_id, "unit", "r1", [
        %{"name" => "p", "outcome" => "failed", "meta" => %{"parameter_id" => 111}},
        %{"name" => "p", "meta" => %{"parameter_id" => 222}},
        %{"name" => "q", "outcome" => "failed", "meta" => %{"parameter_id" => nil}},
        %{"name" => "q"}
      ])
    )

    body = read(ctx)

    assert Enum.map(
             body["data"],
             &{&1["name"], &1["parameter_id"], &1["outcome"], &1["retried"],
              length(&1["attempts"])}
           ) == [
             {"p", 111, "failed", false, 1},
             {"p", 222, "passed", false, 1},
             {"q", nil, "passed", true, 2}
           ]

    assert %{"failed" => 1, "retried" => 1} = body["counts"]
  end

  @tag :performance
  @tag timeout: 180_000, ownership_timeout: 190_000
  test "a run of 100,000 tests reads within 5 seconds", ctx do
    tests =
      for n <- 1..4_000,
          do: %{
            "name" => "does the thing number #{n} in a reasonably long way",
            "path" => ["describe block #{rem(n, 7)}"],
            "duration_us" => rem(n * 7_919, 1_000_003)
          }

    for n <- 1..25, do: store(ctx, report_of_tests(ctx.run_id, "unit", "r#{n}", tests))

    {microseconds, body} = :timer.tc(fn -> read(ctx, %{"sort" => "slowest"}) end)

    assert body["counts"]["all"] == 100_000
    assert microseconds < 5_000_000
  end
end
