defmodule GoodFlowsWeb.Api.V1.ChangeRequestChangeTypeTest do
  # add-change-types, change-requests slice: scenario 5 of its
  # qa-scenarios.md, and what the approved intent set rule reads.
  use GoodFlowsWeb.ConnCase, async: true

  import Ecto.Query, only: [where: 2]
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.GradingFixtures
  import GoodFlows.ReviewFixtures, only: [packet: 3]
  import GoodFlows.SpryFixtures

  alias GoodFlows.ChangeRequests
  alias GoodFlows.Repo
  alias GoodFlows.StoredChangeFixtures
  alias GoodFlows.StoredChanges
  alias GoodFlows.StoredChanges.{Change, Version}

  setup :api_setup

  setup ctx do
    ctx = Map.put(ctx, :project, project_fixture(ctx.account))
    policy!(ctx, 0, %{})
    %{project: ctx.project}
  end

  defp policy!(ctx, previous, settings) do
    policy =
      Map.merge(
        %{
          "format" => "review-policy/1",
          "paths" => [],
          "scenarios" => %{"require_approved_intent" => true}
        },
        settings
      )

    ctx.sk_conn
    |> put_json("/api/v1/projects/#{ctx.project.slug}/review-policy", %{
      "previous_version" => previous,
      "policy" => policy
    })
    |> json_response(201)
  end

  defp cpath(ctx, suffix), do: "/api/v1/projects/#{ctx.project.slug}/changes#{suffix}"

  defp files(id, "chore"),
    do: %{"change.md" => StoredChangeFixtures.change_md(id, "type: chore\n")}

  defp files(id, type) do
    %{
      "change.md" => StoredChangeFixtures.change_md(id, "type: #{type}\n"),
      "qa-scenarios.md" => StoredChangeFixtures.qa_md(id)
    }
  end

  defp push_change!(ctx, id, type) do
    ctx.sk_conn |> post_json(cpath(ctx, ""), %{"id" => id, "title" => id}) |> json_response(201)
    push_version!(ctx, id, %{"files" => files(id, type), "base_version" => 0})
  end

  defp push_version!(ctx, id, body) do
    source = %{"commit" => nil, "branch" => nil, "dirty" => false}

    ctx.sk_conn
    |> post_json(cpath(ctx, "/#{id}/versions"), Map.put(body, "source", source))
    |> json_response(201)
  end

  defp approve!(ctx, id) do
    ctx.member_sk_conn
    |> post_json(cpath(ctx, "/#{id}/state"), %{"to" => "ready_for_agent", "version" => 1})
    |> json_response(200)
  end

  # Opens a change request for a new approved change `id`; its number.
  defp open!(ctx, id, type) do
    push_change!(ctx, id, type)
    approve!(ctx, id)
    link!(ctx, id)
  end

  defp link!(ctx, id) do
    body = %{"title" => id, "source_branch" => "feat/#{id}", "change_id" => id}

    (ctx.sk_conn
     |> post_json(crs_path(ctx.project.slug), body)
     |> json_response(201))["data"][
      "number"
    ]
  end

  defp facts!(ctx, number, head),
    do:
      ctx.sk_conn
      |> post_json(cr_path(ctx.project.slug, number, "/git-facts"), git_facts(head))
      |> json_response(201)

  defp claims!(ctx, number, head) do
    claims = claims(front_matter(head, %{"cr" => number}))

    ctx.sk_conn
    |> post_markdown(cr_path(ctx.project.slug, number, "/claims"), claims)
    |> json_response(201)
  end

  defp verdict(ctx, number) do
    (ctx.sk_conn
     |> get(cr_path(ctx.project.slug, number, "/verdict"))
     |> json_response(200))[
      "data"
    ]
  end

  defp reasons(ctx, number),
    do: Enum.map(verdict(ctx, number)["reasons"], &{&1["rule"], &1["subject"]})

  defp change(ctx, id), do: where(Change, project_id: ^ctx.project.id, change_id: ^id)

  @approval {"scenario_set_approval", []}

  test "scenario 5: only a chore skips the approved intent set", ctx do
    chore = open!(ctx, "a-chore", "chore")
    fix = open!(ctx, "a-fix", "fix")
    feature = open!(ctx, "a-feature", "feature")

    assert reasons(ctx, fix) == [{"git_facts_missing", []}, @approval]
    assert reasons(ctx, feature) == [{"git_facts_missing", []}, @approval]
    assert reasons(ctx, chore) == [{"git_facts_missing", []}]

    policy!(ctx, 1, %{"evidence" => %{"required_workflows" => ["ci"]}})
    facts!(ctx, chore, sha(1))
    claims!(ctx, chore, sha(1))

    assert verdict(ctx, chore)["state"] == "pending"
    assert reasons(ctx, chore) == [{"required_workflow_missing", ["ci"]}]
  end

  test "scenario 5: a chore's review packet asks for no intent set approval", ctx do
    chore = open!(ctx, "a-chore", "chore")
    fix = open!(ctx, "a-fix", "fix")

    ctx.sk_conn
    |> post_json(
      cr_path(ctx.project.slug, chore, "/scenario-sets"),
      set_body(intent_fm("a-chore"))
    )
    |> json_response(201)

    assert %{"approved" => false} = verdict(ctx, chore)["scenarios"]["intent"]

    chore_packet = packet(ctx.sk_conn, ctx.project.slug, chore)
    assert chore_packet["items"] == []
    assert Enum.map(chore_packet["pending"], & &1["rule"]) == ["git_facts_missing"]

    fix_packet = packet(ctx.sk_conn, ctx.project.slug, fix)
    assert fix_packet["items"] == []
    assert @approval in Enum.map(fix_packet["pending"], &{&1["rule"], &1["subject"]})
  end

  test "another project's approved chore with the same id changes nothing", ctx do
    other = %{ctx | project: project_fixture(ctx.account)}
    policy!(other, 0, %{})
    chore = open!(other, "cleanup", "chore")
    fix = open!(ctx, "cleanup", "fix")

    assert reasons(ctx, fix) == [{"git_facts_missing", []}, @approval]
    assert reasons(other, chore) == [{"git_facts_missing", []}]
    assert StoredChanges.approved_types(ctx.project.id, ["cleanup"]) == %{"cleanup" => "fix"}
    assert StoredChanges.approved_types(other.project.id, ["cleanup"]) == %{"cleanup" => "chore"}
  end

  test "the type is the approved version's, not the latest version's", ctx do
    chore = open!(ctx, "a-chore", "chore")
    fix = open!(ctx, "a-fix", "fix")

    # The change row carries the latest version's type.
    Repo.update_all(change(ctx, "a-chore"), set: [type: "fix"])
    Repo.update_all(change(ctx, "a-fix"), set: [type: "chore"])
    facts!(ctx, chore, sha(1))
    facts!(ctx, fix, sha(2))

    refute @approval in reasons(ctx, chore)
    assert @approval in reasons(ctx, fix)
  end

  test "a change with no approved version, or a version stored without a type, keeps the rule",
       ctx do
    number = open!(ctx, "a-chore", "chore")
    change = Repo.one!(change(ctx, "a-chore"))

    Repo.update_all(change(ctx, "a-chore"), set: [approved_version: nil])
    facts!(ctx, number, sha(1))
    assert @approval in reasons(ctx, number)

    Repo.update_all(change(ctx, "a-chore"), set: [approved_version: 1])
    facts!(ctx, number, sha(2))
    refute @approval in reasons(ctx, number)

    Repo.update_all(where(Version, stored_change_id: ^change.id), set: [type: nil])
    facts!(ctx, number, sha(3))
    assert @approval in reasons(ctx, number)

    unstored = create_cr_linked_before!(ctx.sk_conn, ctx.project, "ghost")["number"]
    facts!(ctx, unstored, sha(4))
    assert @approval in reasons(ctx, unstored)
  end

  test "a chore's intent set stays ungraded until someone approves it", ctx do
    number = open!(ctx, "a-chore", "chore")
    facts!(ctx, number, sha(1))
    claims!(ctx, number, sha(1))
    assert verdict(ctx, number)["state"] == "mergeable"

    path = cr_path(ctx.project.slug, number, "/scenario-sets")

    digest =
      (ctx.sk_conn
       |> post_json(path, set_body(intent_fm("a-chore")))
       |> json_response(201))[
        "data"
      ]["digest"]

    ungraded = verdict(ctx, number)
    assert ungraded["reasons"] == []
    assert %{"graded" => false, "approved" => false} = ungraded["scenarios"]["intent"]

    ctx.member_sk_conn
    |> post_json(path <> "/intent/approvals", %{"digest" => digest})
    |> json_response(201)

    assert reasons(ctx, number) == [{"scenario_results_missing", ["intent"]}]
  end

  test "the approving move recomputes nothing; the next verdict reads the type", ctx do
    push_change!(ctx, "late", "chore")
    number = create_cr_linked_before!(ctx.sk_conn, ctx.project, "late")["number"]
    facts!(ctx, number, sha(1))
    before = verdict(ctx, number)
    assert @approval in reasons(ctx, number)

    approve!(ctx, "late")
    assert verdict(ctx, number) == before

    claims!(ctx, number, sha(1))
    assert reasons(ctx, number) == []
  end

  test "an archived and a done chore still need no intent set", ctx do
    number = open!(ctx, "a-chore", "chore")
    other = link!(ctx, "a-chore")

    archived = Map.put(files("a-chore", "chore"), "verification.md", verification("a-chore"))
    push_version!(ctx, "a-chore", %{"files" => archived, "base_version" => 1, "archive" => true})

    facts!(ctx, number, sha(1))
    claims!(ctx, number, sha(1))
    assert reasons(ctx, number) == []

    merge = %{"merged_commit" => sha(9), "target_branch" => "main"}

    merged =
      ctx.sk_conn
      |> post_json(cr_path(ctx.project.slug, number, "/merged"), merge)
      |> json_response(200)

    assert merged["data"]["state"] == "merged"
    assert Repo.one!(change(ctx, "a-chore")).state == "done"

    facts!(ctx, other, sha(2))
    assert reasons(ctx, other) == [{"claims_missing", [sha(2)]}]
  end

  defp verification(id), do: StoredChangeFixtures.verification_md(id)

  def query_sent(_event, _measurements, %{query: query}, {test, id}) do
    if self() == test and query =~ "stored_change_versions", do: send(test, {id, query})
  end

  defp type_reads(fun) do
    id = {__MODULE__, make_ref()}
    :telemetry.attach(id, [:good_flows, :repo, :query], &__MODULE__.query_sent/4, {self(), id})

    try do
      fun.()

      Stream.repeatedly(fn -> receive do: ({^id, _query} -> 1), after: (0 -> nil) end)
      |> Enum.take_while(& &1)
      |> length()
    after
      :telemetry.detach(id)
    end
  end

  test "recomputing many change requests reads their types in one query", ctx do
    numbers =
      for {id, type} <- [{"c-one", "chore"}, {"c-two", "chore"}, {"f-one", "fix"}],
          do: open!(ctx, id, type)

    before = Enum.map(numbers, &Map.delete(verdict(ctx, &1), "computed_at"))

    assert type_reads(fn -> ChangeRequests.recompute_project(ctx.project.id) end) == 1
    assert Enum.map(numbers, &Map.delete(verdict(ctx, &1), "computed_at")) == before

    policy!(ctx, 1, %{"scenarios" => %{"require_approved_intent" => false}})
    assert type_reads(fn -> ChangeRequests.recompute_project(ctx.project.id) end) == 0
  end

  test "recomputing the children of a change request reads their types in one query", ctx do
    parent = create_cr(ctx.sk_conn, ctx.project.slug)["number"]

    children =
      for id <- ["c-one", "c-two"] do
        number = open!(ctx, id, "chore")

        ctx.sk_conn
        |> put_json(cr_path(ctx.project.slug, number, "/parent"), %{"number" => parent})
        |> json_response(200)

        number
      end

    close = fn ->
      ctx.sk_conn |> post(cr_path(ctx.project.slug, parent, "/close")) |> json_response(200)
    end

    assert type_reads(close) == 1

    for number <- children,
        do: assert(reasons(ctx, number) == [{"git_facts_missing", []}, {"parent_closed", ["1"]}])
  end
end
