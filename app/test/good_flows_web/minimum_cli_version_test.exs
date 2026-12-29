defmodule GoodFlowsWeb.MinimumCliVersionTest do
  use GoodFlowsWeb.ConnCase, async: true

  import GoodFlows.SpryFixtures
  import GoodFlows.WorkflowRunFixtures

  alias GoodFlows.ReviewPolicies.Glob
  alias GoodFlowsWeb.{ApiVersion, MinimumCliVersion}

  @repo Path.expand("../../..", __DIR__)

  describe "goodflows/review-policy.toml" do
    test "sends a change of the minimum to a person, and not one of the server version" do
      rules =
        Regex.scan(~r/^\[\[paths\]\]\nglob = "(.+)"\noutcome = "needs_review"$/m, policy())

      globs = for [_rule, glob] <- rules, do: glob

      assert matches_any?(globs, MinimumCliVersion)
      refute matches_any?(globs, ApiVersion)
    end

    test "counts a change of either as evidence" do
      [_before, evidence] = String.split(policy(), "\n[evidence]\n")
      [ignored, _after] = String.split(evidence, "\n]\n", parts: 2)
      globs = for [_line, glob] <- Regex.scan(~r/^  "(.+)",$/m, ignored), do: glob

      assert globs != []
      refute matches_any?(globs, MinimumCliVersion)
      refute matches_any?(globs, ApiVersion)
    end
  end

  describe "a CLI older than the minimum" do
    setup :api_setup

    test "uploads a run and gets the answer a supported CLI gets", ctx do
      project = project_fixture(ctx.account)
      path = "/api/v1/projects/#{project.slug}/workflow-runs"

      answers =
        for version <- ["0.7.0", MinimumCliVersion.current(), "99.0.0"] do
          run_id = Ecto.UUID.generate()
          document = Map.put(goodflows("minimal"), "run_id", run_id)

          answer =
            ctx.sk_conn
            |> put_req_header("content-type", "application/json")
            |> put_req_header("user-agent", "goodflows/#{version} test-reports/1 workflow-runs/1")
            |> post(path, Jason.encode!(document))
            |> json_response(201)

          assert ctx.sk_conn |> get(path <> "/" <> run_id) |> json_response(200)
          Map.drop(answer["data"], ["id", "run_id"])
        end

      assert [%{"duplicate" => false}] = Enum.uniq(answers)
    end
  end

  defp policy, do: File.read!(Path.join(@repo, "goodflows/review-policy.toml"))

  defp matches_any?(globs, module) do
    source = module.module_info(:compile)[:source] |> to_string() |> Path.relative_to(@repo)
    Enum.any?(globs, &Regex.match?(Glob.compile(&1), source))
  end
end
