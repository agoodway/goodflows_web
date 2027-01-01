defmodule GoodFlowsWeb.Plugs.SentryContextTest do
  use GoodFlowsWeb.ConnCase, async: true

  import GoodFlows.SpryFixtures, only: [project_fixture: 1]
  import GoodFlows.TestReportFixtures, only: [report_json: 1]
  import GoodFlows.WorkflowRunFixtures, only: [stored_run: 3]

  alias GoodFlowsWeb.Plugs.SentryContext
  alias GoodFlowsWeb.SentryScrubber

  @opts [body_scrubber: {SentryScrubber, :scrub}]

  # The Sentry request context the plug sets for `conn`.
  defp context(conn) do
    assert SentryContext.call(conn, SentryContext.init(@opts)) == conn
    Sentry.Context.get_all().request
  end

  defp query_context(query), do: context(%{build_conn(:get, "/x") | query_string: query})

  test "every spelling of a search parameter is left out, and the rest stays as sent" do
    for query <- [
          "search=SECRET",
          "search=SECRET&search=SECRET",
          "%73earch=SECRET",
          "search[]=SECRET&search%5B%5D=SECRET",
          "search[a][b]=SECRET",
          "x[search]=SECRET",
          "x[][search]=SECRET",
          "search=SECRET&x[][search]=SECRET",
          "search=SECRET%zz",
          "search%=SECRET",
          "search[=SECRET",
          "search]=SECRET"
        ] do
      request = query_context("b=%41&#{query}&a[]=1&a[]=2&b=+c")

      assert request.query_string == "b=%41&a[]=1&a[]=2&b=+c", query
      assert request.url =~ "/x?b=%41&a[]=1&a[]=2&b=+c"
      assert request.data["a"] == ["1", "2"]
      refute inspect(request) =~ "SECRET"
    end
  end

  test "a service webhook setup request leaves out its token and key" do
    conn =
      %{build_conn(:post, "/webhook-setup/TOKENSECRET") | query_string: "a=TOKENSECRET"}
      |> Map.put(:body_params, %{"setup" => %{"bearer_token" => "KEYSECRET"}})
      |> Map.put(:params, %{"setup" => %{"bearer_token" => "KEYSECRET"}})

    request = context(conn)
    assert request.url =~ "/webhook-setup/[FILTERED]"
    refute inspect(request) =~ "TOKENSECRET"
    refute inspect(request) =~ "KEYSECRET"
  end

  test "a map with a nil key is kept" do
    assert query_context("x[][a]=1&x[a]=2&search=SECRET").data ==
             %{"x" => %{nil => %{"a" => "1"}, "a" => "2"}}
  end

  test "a query that cannot be decoded is left out" do
    nested = "a" <> String.duplicate("[b]", 1_000) <> "=1"

    for query <- ["a=%ff", "%ff=a", "a=\xFF", nested], query = "search=SECRET&#{query}" do
      request = query_context(query)

      assert request.query_string == ""
      refute inspect(request) =~ "SECRET"
    end
  end

  test "the query of a route that returns links is left out for every spelling of its path" do
    for path <- [
          "/api/v1/projects/web/verify-runs/1",
          "/%61pi/v1/projects/web/verify%2druns/1",
          "/api/v1/projects/web/verify%2Druns/%zz",
          "/accounts/acme/mcp",
          "/%61ccounts/acme/%6Dcp"
        ] do
      request = context(%{build_conn(:get, path) | query_string: "scenario=SECRET"})

      assert request.url =~ path
      refute inspect(request) =~ "SECRET", path
    end
  end

  test "search and the arguments of every tool call are left out of any JSON body" do
    tool = %{"name" => "list_run_tests", "arguments" => %{"search" => "SECRET", "job" => "unit"}}
    verify_run = %{"name" => "get_verify_run", "arguments" => %{"run_id" => "SECRET"}}
    kept_run = %{"name" => "get_verify_run"}
    answer = %{"name" => "answer_review_item", "arguments" => %{"note" => "SECRET"}}

    for {body, kept} <- [
          {%{"params" => tool}, %{"params" => %{"name" => "list_run_tests"}}},
          {%{"params" => answer}, %{"params" => %{"name" => "answer_review_item"}}},
          {[[tool], 1, nil],
           %{"_json" => [[%{tool | "arguments" => %{"job" => "unit"}}], 1, nil]}},
          {[%{"params" => verify_run}, 1], %{"_json" => [%{"params" => kept_run}, 1]}},
          {%{"_json" => %{"params" => verify_run}}, %{"_json" => %{"params" => kept_run}}},
          {%{"_json" => [%{"params" => verify_run}], "params" => verify_run},
           %{"_json" => [%{"params" => kept_run}], "params" => kept_run}},
          {%{"params" => %{verify_run | "arguments" => "SECRET"}}, %{"params" => kept_run}},
          {%{"search" => %{"a" => ["SECRET"]}}, %{}},
          {"text", %{"_json" => "text"}},
          {nil, %{"_json" => nil}}
        ] do
      request =
        build_conn(:post, "/x", Jason.encode!(body))
        |> put_req_header("content-type", "application/json")
        |> Plug.Parsers.call(Plug.Parsers.init(parsers: [:json], json_decoder: Jason))
        |> context()

      assert request.data == kept
    end
  end

  describe "in the endpoint" do
    setup :api_setup

    setup ctx do
      project = project_fixture(ctx.account)
      run_id = Ecto.UUID.generate()
      stored_run(ctx.account, project, %{run_id: run_id})
      %{path: "/api/v1/projects/#{project.slug}", run_id: run_id}
    end

    test "a search inside a list is answered on any route", ctx do
      query = "?search=term&x[][search]=value"

      for path <- [ctx.path <> "/workflow-runs/#{ctx.run_id}/tests", "/api/v1/projects"] do
        assert ctx.sk_conn |> get(path <> query) |> json_response(200)
        assert build_conn() |> get(path <> query) |> json_response(401)
      end
    end

    test "a raw-body route, whose query is not decoded before the plug, is answered", ctx do
      assert ctx.sk_conn
             |> put_req_header("content-type", "application/json")
             |> post(
               ctx.path <> "/test-reports?a=%zz&search=term&x[][search]=value",
               report_json("complete")
             )
             |> json_response(201)
    end
  end
end
