defmodule GoodFlowsWeb.Api.V1.ChangeRequestFlowTest do
  use GoodFlowsWeb.ConnCase, async: true

  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.SpryFixtures
  import GoodFlows.WorkflowRunFixtures
  import OpenApiSpex.TestAssertions

  alias GoodFlows.{AccountsFixtures, Repo, TrustedProducer}
  alias GoodFlowsWeb.ApiSpec

  @cases Path.expand("../../../../support/fixtures/enforcement/cases", __DIR__)

  setup :api_setup

  setup ctx do
    %{project: project_fixture(ctx.account)}
  end

  test "create, facts, claims, a passing ci run, policy, ready, mergeable, merge", ctx do
    slug = ctx.project.slug
    head = sha(1)

    cr = create_cr(ctx.sk_conn, slug)
    assert %{"number" => 1, "state" => "draft", "head" => nil, "merge" => nil} = cr

    assert ctx.sk_conn
           |> post_json(cr_path(slug, 1, "/git-facts"), git_facts(head))
           |> json_response(201)
           |> get_in(["data", "head"]) == head

    claims = claims(front_matter(head, %{"cr" => 1}))

    assert ctx.sk_conn
           |> post_markdown(cr_path(slug, 1, "/claims"), claims)
           |> json_response(201)
           |> get_in(["data", "description"]) == claims

    run =
      minimal()
      |> Map.put("workflow", "ci")
      |> Map.put("source", %{"commit" => head})

    assert ctx.sk_conn
           |> post_json("/api/v1/projects/#{slug}/workflow-runs", run)
           |> json_response(201)

    policy = %{
      "previous_version" => 0,
      "policy" => %{
        "format" => "review-policy/1",
        "evidence" => %{"required_workflows" => ["ci"]}
      },
      "note" => "Require ci"
    }

    assert %{"data" => %{"version" => 1}} =
             ctx.sk_conn
             |> put_json("/api/v1/projects/#{slug}/review-policy", policy)
             |> json_response(201)

    assert ctx.sk_conn
           |> post(cr_path(slug, 1, "/ready"))
           |> json_response(200)
           |> get_in(["data", "state"]) == "open"

    verdict = ctx.sk_conn |> get(cr_path(slug, 1, "/verdict")) |> json_response(200)

    assert %{"state" => "mergeable", "reasons" => [], "head" => ^head, "policy_version" => 1} =
             verdict["data"]

    merged =
      ctx.sk_conn
      |> post_json(cr_path(slug, 1, "/merged"), %{
        "merged_commit" => sha(2),
        "target_branch" => "main"
      })
      |> json_response(200)

    assert %{
             "state" => "merged",
             "merge" => %{
               "verdict_state" => "mergeable",
               "merged_without_mergeable_verdict" => false,
               "head" => ^head,
               "policy_version" => 1
             }
           } = merged["data"]

    assert [%{"to_state" => "open"}, %{"to_state" => "merged"}] = merged["data"]["history"]
  end

  test "verdict inputs show strict workflow evidence, unqualified then qualified", ctx do
    slug = ctx.project.slug
    web = @cases |> Path.join("E25.json") |> File.read!() |> Jason.decode!() |> Map.fetch!("web")
    head = web["commits"]["head"]
    %{"trusted" => trusted, "untrusted" => untrusted} = web["documents"]

    create_cr(ctx.sk_conn, slug)

    ctx.sk_conn
    |> post_json(cr_path(slug, 1, "/git-facts"), git_facts(head))
    |> json_response(201)

    ctx.sk_conn
    |> post_markdown(cr_path(slug, 1, "/claims"), claims(front_matter(head, %{"cr" => 1})))
    |> json_response(201)

    policy = %{"previous_version" => 0, "policy" => web["policies"]["strict"]}

    ctx.sk_conn
    |> put_json("/api/v1/projects/#{slug}/review-policy", policy)
    |> json_response(201)

    ctx.sk_conn |> post(cr_path(slug, 1, "/ready")) |> json_response(200)

    runs = "/api/v1/projects/#{slug}/workflow-runs"
    ctx.sk_conn |> post_json(runs, untrusted) |> json_response(201)

    verdict = ctx.pk_conn |> get(cr_path(slug, 1, "/verdict")) |> json_response(200)
    assert_schema(verdict, "VerdictResponse", ApiSpec.spec())

    assert verdict["data"]["inputs"]["workflow_evidence"] == %{
             "backend" => %{
               "state" => "unqualified",
               "run_id" => nil,
               "detail" => "untrusted_producer",
               "strict" => true
             }
           }

    assert verdict["data"]["inputs"]["resolution_workflow_evidence"] == nil

    assert [%{"rule" => "required_workflow_unqualified", "outcome" => "pending"}] =
             verdict["data"]["reasons"]

    account_user = Repo.preload(ctx.sk_key, :account_user).account_user

    {_key, token} =
      AccountsFixtures.api_key_fixture(account_user, %{
        type: :private,
        name: TrustedProducer.name_for(ctx.project.id)
      })

    api_conn(token) |> post_json(runs, trusted) |> json_response(201)

    verdict = ctx.sk_conn |> get(cr_path(slug, 1, "/verdict")) |> json_response(200)
    assert_schema(verdict, "VerdictResponse", ApiSpec.spec())

    assert verdict["data"]["inputs"]["workflow_evidence"] == %{
             "backend" => %{
               "state" => "qualified",
               "run_id" => trusted["run_id"],
               "detail" => nil,
               "strict" => true
             }
           }

    assert verdict["data"]["inputs"]["required_workflows"] == %{"backend" => trusted["run_id"]}
    refute Enum.any?(verdict["data"]["reasons"], &(&1["rule"] =~ "workflow"))
  end
end
