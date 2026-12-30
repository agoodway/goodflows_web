# accept-covering-scenarios-after-approval: a change approval credited to
# an intent set that only adds covering scenarios, and an archive push
# that only adds them. Scenario numbers are qa-scenarios.md's.
defmodule GoodFlowsWeb.Api.V1.ScenarioSetAdditionsTest do
  use GoodFlowsWeb.ConnCase, async: true

  import Ecto.Query
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.ReviewFixtures
  import GoodFlows.SpryFixtures
  import OpenApiSpex.TestAssertions

  alias GoodFlows.Repo
  alias GoodFlows.ScenarioSets.{Decision, Version}
  alias GoodFlowsWeb.ApiSpec

  @delta """
  ## ADDED Requirements

  ### Requirement: Export is audited
  Refs: D1
  Every export SHALL write an audit entry.

  #### Scenario: Audit entry written
  - **WHEN** a member exports a list
  - **THEN** an audit entry names the member
  """

  @intro "\n# QA: add-x\n\nRun these on a project with exports.\n\n## Scenarios\n\n"
  @s1 "### 1. Export writes an audit entry (Must)\n\n1. Export a list.\n   - Expect: an audit entry.\n\n"
  @s2 "### 2. Export of an empty list (Should)\n\n1. Export an empty list.\n   - Expect: no error.\n"
  @s3 "### 3. Export of a deleted user (Must)\n\n1. Export a deleted user's list.\n   - Expect: an audit entry.\n"
  @s4 "### 4. Export of a renamed user (Could)\n\n1. Export a renamed user's list.\n   - Expect: an audit entry.\n"

  setup :api_setup

  setup ctx do
    project = project_fixture(ctx.account)
    policy!(ctx.sk_conn, project.slug, %{"scenarios" => %{"require_approved_intent" => true}})

    ctx.sk_conn
    |> put_json("/api/v1/projects/#{project.slug}/specs", %{
      "commit" => String.duplicate("a", 40),
      "files" => %{
        "goodflows/specs/exports/spec.md" =>
          "# exports Specification\n\n## Purpose\n\nExports.\n\n## Requirements\n"
      },
      "archived" => []
    })
    |> json_response(201)

    owner = Repo.preload(ctx.sk_key, :account_user).account_user
    {_k2, k2_token} = GoodFlows.AccountsFixtures.api_key_fixture(owner, %{type: :private})
    mate = GoodFlows.AccountsFixtures.user_fixture()
    mate_au = GoodFlows.AccountsFixtures.account_user_fixture(ctx.account, mate, :member)

    {_mate_key, mate_token} =
      GoodFlows.AccountsFixtures.api_key_fixture(mate_au, %{type: :private})

    %{
      project: project,
      owner: owner,
      k2_conn: api_conn(k2_token),
      mate_conn: api_conn(mate_token)
    }
  end

  ## Files

  defp entry(id, name, priority, covers \\ :audited) do
    head = ~s(  - id: #{id}\n    name: "#{name}"\n    priority: #{priority}\n)

    case covers do
      :none -> head
      :audited -> head <> covers("Export is audited")
      requirement -> head <> covers(requirement)
    end
  end

  defp covers(requirement),
    do:
      ~s(    covers:\n      - capability: "exports"\n        requirement: "#{requirement}"\n) <>
        "        implied: true\n"

  defp e1(priority \\ "must"), do: entry(1, "Export writes an audit entry", priority)
  defp e2, do: entry(2, "Export of an empty list", "should", :none)
  defp e3(covers \\ :audited), do: entry(3, "Export of a deleted user", "must", covers)
  defp e4, do: entry(4, "Export of a renamed user", "could")

  defp file(id, entries, sections, specs \\ "uncommitted") do
    "---\nformat: qa-scenarios/2\nsource: intent\nchange: \"#{id}\"\nspecs: #{specs}\n" <>
      "review: null\nscenarios:\n" <>
      Enum.join(entries) <> "---\n" <> @intro <> Enum.join(sections)
  end

  # F: scenarios 1 and 2. F+3 appends scenario 3 after a blank line, so
  # scenario 2's section in F+3 ends with that blank line.
  defp f(id), do: file(id, [e1(), e2()], [@s1, @s2])
  defp f3(id), do: file(id, [e1(), e2(), e3()], [@s1, @s2 <> "\n", @s3])

  defp f34(id),
    do: file(id, [e1(), e2(), e3(), e4()], [@s1, @s2 <> "\n", @s3 <> "\n", @s4])

  # F': F+3 with one step of scenario 1 reworded.
  defp f_edited(id), do: String.replace(f3(id), "Export a list.", "Export a long list.")

  defp sha256_hex(text), do: :sha256 |> :crypto.hash(text) |> Base.encode16(case: :lower)

  # The CLI's section digests: each section's bytes from its heading to the
  # next heading of the same or a higher level, or the end of the file.
  defp digests_of(content) do
    [_front, body] = String.split(content, "\n---\n", parts: 2)
    [_intro, scenarios] = String.split(body, "## Scenarios\n\n", parts: 2)

    ~r/(?=^### )/m
    |> Regex.split(scenarios, trim: true)
    |> Enum.map(fn section ->
      [id, _rest] = String.split(String.replace_prefix(section, "### ", ""), ".", parts: 2)
      %{"id" => id, "sha256" => sha256_hex(section)}
    end)
  end

  defp body(content, sections \\ nil),
    do: %{
      "content" => content,
      "sections" => sections || digests_of(content),
      "approval" => "change"
    }

  ## Changes and change requests

  defp api(ctx, suffix), do: "/api/v1/projects/#{ctx.project.slug}#{suffix}"

  defp change_md(id) do
    GoodFlows.StoredChangeFixtures.change_md(
      id,
      "capabilities: [exports]\n" <>
        "decisions:\n" <>
        "  - {id: D1, question: \"Audit?\", answer: \"Yes\", by: user, why: \"Asked\"}\n"
    )
  end

  # Pushes version 1 of change `id` with `pusher`, holding `qa` and the
  # exports delta, moves it to ready_for_agent with `mover`, and opens a
  # change request linking it. Returns the change request's number.
  defp approved_change!(ctx, id, qa, pusher, mover) do
    pusher |> post_json(api(ctx, "/changes"), %{"id" => id, "title" => id}) |> json_response(201)

    pushed =
      pusher
      |> post_json(api(ctx, "/changes/#{id}/versions"), %{
        "files" => %{
          "change.md" => change_md(id),
          "qa-scenarios.md" => qa,
          "specs/exports/spec.md" => @delta
        },
        "source" => %{"commit" => nil, "branch" => nil, "dirty" => false},
        "base_version" => 0
      })
      |> json_response(201)

    assert pushed["data"]["validation"]["valid"] == true, inspect(pushed["data"]["validation"])

    mover
    |> post_json(api(ctx, "/changes/#{id}/state"), %{"to" => "ready_for_agent", "version" => 1})
    |> json_response(200)

    create_cr(ctx.sk_conn, ctx.project.slug, %{"change_id" => id})["number"]
  end

  defp upload(conn, ctx, number, body),
    do: post_json(conn, cr_path(ctx.project.slug, number, "/scenario-sets"), body)

  defp decisions_on(content),
    do: Repo.all(from d in Decision, where: d.digest == ^sha256_hex(content), order_by: d.id)

  defp shown(ctx, number, version),
    do:
      ctx.sk_conn
      |> get(cr_path(ctx.project.slug, number, "/scenario-sets/intent/versions/#{version}"))
      |> json_response(200)

  defp refused, do: %{"recorded" => false, "reason" => "content_differs"}

  defp approver!(ctx, approver) do
    ctx.sk_conn
    |> put_json(api(ctx, "/review-policy"), %{
      "previous_version" => GoodFlows.ReviewPolicies.current(ctx.project).version,
      "policy" => %{
        "format" => "review-policy/1",
        "scenarios" => %{"require_approved_intent" => true, "approver" => approver}
      }
    })
    |> json_response(201)
  end

  ## Archive pushes

  defp start!(ctx, id) do
    ctx.sk_conn
    |> post_json(api(ctx, "/changes/#{id}/state"), %{"to" => "in_progress"})
    |> json_response(200)
  end

  defp archive(ctx, id, qa, base) do
    ctx.sk_conn
    |> post_json(api(ctx, "/changes/#{id}/versions"), %{
      "files" => %{
        "change.md" => change_md(id),
        "qa-scenarios.md" => qa,
        "specs/exports/spec.md" => @delta,
        "verification.md" => GoodFlows.StoredChangeFixtures.verification_md(id)
      },
      "source" => %{"commit" => nil, "branch" => nil, "dirty" => false},
      "base_version" => base,
      "archive" => true
    })
  end

  defp change(ctx, id), do: ctx.sk_conn |> get(api(ctx, "/changes/#{id}")) |> json_response(200)

  defp transitions(ctx, id),
    do: ctx.sk_conn |> get(api(ctx, "/changes/#{id}/transitions")) |> json_response(200)

  # The refused archive push's state is in_progress, in_review or done,
  # where the only move is abandoned once no change request is active.
  defp assert_reapproval_steps(message) do
    assert message =~ "close the change's draft and open change requests, abandon the change"
    assert message =~ "approve it by moving the change to Ready for agent, start it"
    assert message =~ "a change in Done cannot be moved, so carry the work in a new change"
    refute message =~ "move the change to Ready for agent"
  end

  # F with scenario 4 added after scenario 2, leaving out scenario 3.
  defp f4(id), do: file(id, [e1(), e2(), e4()], [@s1, @s2 <> "\n", @s4])

  describe "an archive push under scenarios.approver any" do
    setup ctx do
      number = approved_change!(ctx, "add-x", f("add-x"), ctx.sk_conn, ctx.sk_conn)
      start!(ctx, "add-x")
      %{number: number}
    end

    test "scenario 9: an archive push with an added covering scenario is accepted", ctx do
      moves = transitions(ctx, "add-x")
      stored = ctx |> archive("add-x", f3("add-x"), 1) |> json_response(201)

      assert %{
               "version" => 2,
               "archived" => true,
               "state" => "in_progress",
               "approved_version" => 1
             } = stored["data"]

      assert %{"state" => "in_progress", "version" => 2, "archived" => true} =
               change(ctx, "add-x")["data"]

      assert transitions(ctx, "add-x") == moves
    end

    test "scenario 10: an archive push that edits or removes an approved scenario is refused",
         ctx do
      edited = ctx |> archive("add-x", f_edited("add-x"), 1) |> json_response(422)
      assert %{"files.qa-scenarios.md" => [message]} = edited["errors"]
      assert message =~ "the section of approved scenario 1 changed"
      assert message =~ "restore its section as approved"
      refute message =~ "long list"
      assert change(ctx, "add-x")["data"]["version"] == 1

      without_two = file("add-x", [e1()], [@s1])
      removed = ctx |> archive("add-x", without_two, 1) |> json_response(422)
      assert %{"files.qa-scenarios.md" => [message]} = removed["errors"]
      assert message =~ "approved scenario 2 is missing"
      assert message =~ "restore its front matter entry and its section as approved"
      assert change(ctx, "add-x")["data"]["version"] == 1
      assert [_one] = Repo.all(from v in GoodFlows.StoredChanges.Version, select: v.id)
    end

    test "an archive push that edits an approved scenario with a stale base_version is version_conflict",
         ctx do
      for base <- [0, 2] do
        conflict = ctx |> archive("add-x", f_edited("add-x"), base) |> json_response(409)
        assert %{"error" => "version_conflict", "latest_version" => 1} = conflict["errors"]
        refute Map.has_key?(conflict["errors"], "files.qa-scenarios.md")
      end

      assert change(ctx, "add-x")["data"]["version"] == 1
    end

    test "an archive push that edits an approved scenario to a done, archived change is change_archived",
         ctx do
      ctx |> archive("add-x", f3("add-x"), 1) |> json_response(201)

      Repo.update_all(
        from(c in GoodFlows.StoredChanges.Change, where: c.change_id == "add-x"),
        set: [state: "done"]
      )

      refused = ctx |> archive("add-x", f_edited("add-x"), 2) |> json_response(409)
      assert %{"error" => "change_archived"} = refused["errors"]
      refute Map.has_key?(refused["errors"], "files.qa-scenarios.md")
      assert %{"version" => 2, "archived" => true} = change(ctx, "add-x")["data"]
      assert [_one, _two] = Repo.all(from v in GoodFlows.StoredChanges.Version, select: v.id)
    end

    test "scenario 11: a second archive push is measured against the approved version", ctx do
      ctx |> archive("add-x", f3("add-x"), 1) |> json_response(201)
      second = ctx |> archive("add-x", f34("add-x"), 2) |> json_response(201)
      assert %{"version" => 3, "archived" => true} = second["data"]
      assert %{"version" => 3, "archived" => true} = change(ctx, "add-x")["data"]

      third = ctx |> archive("add-x", f4("add-x"), 3) |> json_response(201)
      assert %{"version" => 4, "archived" => true, "approved_version" => 1} = third["data"]
    end

    test "a refusal names the approved file or the change at fault and what to do next", ctx do
      # The push's own validation refuses a pushed file whose front matter
      # does not parse, so only the approved file can be the one at fault.
      [approved] = Repo.all(GoodFlows.StoredChanges.Version)
      broken = Map.put(approved.files, "qa-scenarios.md", "# QA: long list\n")
      approved |> Ecto.Changeset.change(files: broken) |> Repo.update!()

      reference = ctx |> archive("add-x", f3("add-x"), 1) |> json_response(422)
      assert %{"files.qa-scenarios.md" => [message]} = reference["errors"]
      assert message =~ "the approved version's qa-scenarios.md is not an intent set"
      assert_reapproval_steps(message)
      refute message =~ "long list"

      Repo.update_all(
        from(c in GoodFlows.StoredChanges.Change, where: c.change_id == "add-x"),
        set: [approved_version: nil]
      )

      unapproved = ctx |> archive("add-x", f3("add-x"), 1) |> json_response(422)
      assert %{"files.qa-scenarios.md" => [message]} = unapproved["errors"]
      assert message =~ "the change has no approved version"
      assert_reapproval_steps(message)
      assert change(ctx, "add-x")["data"]["version"] == 1
    end

    test "an approved section at another heading level or inside an added one is named so",
         ctx do
      demoted = String.replace(f3("add-x"), "### 2.", "#### 2.")
      inside_three = file("add-x", [e1(), e2(), e3()], [@s1, @s3 <> "\n", "#" <> @s2])

      for qa <- [demoted, inside_three] do
        refused = ctx |> archive("add-x", qa, 1) |> json_response(422)
        assert %{"files.qa-scenarios.md" => [message]} = refused["errors"]
        assert message =~ "top-level sections no longer match the approved file"
        assert message =~ "changed heading level or sits inside another scenario's section"
        assert message =~ "restore each approved section's heading, level and position"
        refute message =~ "another order"
        refute message =~ "empty list"
      end

      assert change(ctx, "add-x")["data"]["version"] == 1
    end

    test "with no approved_version, the credit measures against the approving move's version",
         ctx do
      ctx |> archive("add-x", f3("add-x"), 1) |> json_response(201)

      Repo.update_all(
        from(c in GoodFlows.StoredChanges.Change, where: c.change_id == "add-x"),
        set: [approved_version: nil, state: "done"]
      )

      created = ctx.k2_conn |> upload(ctx, ctx.number, body(f3("add-x"))) |> json_response(201)
      assert created["data"]["change_approval"] == %{"recorded" => true, "added" => ["3"]}
      assert [%{change_version: 2, added_scenarios: ["3"]}] = decisions_on(f3("add-x"))
    end
  end

  describe "under scenarios.approver any" do
    setup ctx, do: %{number: approved_change!(ctx, "add-x", f("add-x"), ctx.sk_conn, ctx.sk_conn)}

    test "scenario 1: an added covering scenario is credited with the change approval", ctx do
      created = ctx.k2_conn |> upload(ctx, ctx.number, body(f3("add-x"))) |> json_response(201)
      assert_schema(created, "ScenarioSetVersionResponse", ApiSpec.spec())
      assert created["data"]["change_approval"] == %{"recorded" => true, "added" => ["3"]}
      assert created["data"]["approved"] == true

      shown = shown(ctx, ctx.number, created["data"]["version"])
      assert_schema(shown, "ScenarioSetVersionResponse", ApiSpec.spec())
      user_id = ctx.owner.user_id

      assert [
               %{
                 "decision" => "approve",
                 "channel" => "change",
                 "change" => %{"id" => "add-x", "version" => 1, "added" => ["3"]},
                 "decided_by" => %{"user_id" => ^user_id}
               }
             ] = shown["data"]["decisions"]

      pk =
        ctx.pk_conn
        |> get(cr_path(ctx.project.slug, ctx.number, "/scenario-sets/intent/versions/1"))

      assert [%{"change" => %{"added" => ["3"]}}] = json_response(pk, 200)["data"]["decisions"]

      again = ctx.k2_conn |> upload(ctx, ctx.number, body(f3("add-x"))) |> json_response(200)
      assert again["data"]["change_approval"] == %{"recorded" => true, "added" => ["3"]}
      assert [_one] = decisions_on(f3("add-x"))
    end

    test "scenario 1: the approval event carries no added ids", ctx do
      ctx.k2_conn |> upload(ctx, ctx.number, body(f3("add-x"))) |> json_response(201)

      [event] =
        Repo.all(
          from e in GoodFlows.ProjectEvents.Event,
            where: e.project_id == ^ctx.project.id and e.type == "scenario_set_approved"
        )

      refute Map.has_key?(event.data, "added")
    end

    test "scenario 2: the exact approved file is still credited, with nothing added", ctx do
      empty = sha256_hex("")
      sections = Enum.map(digests_of(f("add-x")), &%{&1 | "sha256" => empty})

      created =
        ctx.k2_conn |> upload(ctx, ctx.number, body(f("add-x"), sections)) |> json_response(201)

      assert created["data"]["change_approval"] == %{"recorded" => true, "added" => []}

      assert [%{"change" => %{"id" => "add-x", "version" => 1, "added" => []}}] =
               shown(ctx, ctx.number, 1)["data"]["decisions"]
    end

    test "scenario 3: an edited approved scenario sent with its old digest is not credited",
         ctx do
      old_one = Enum.find(digests_of(f("add-x")), &(&1["id"] == "1"))

      sections =
        Enum.map(digests_of(f_edited("add-x")), fn
          %{"id" => "1"} -> old_one
          other -> other
        end)

      created =
        ctx.k2_conn
        |> upload(ctx, ctx.number, body(f_edited("add-x"), sections))
        |> json_response(201)

      assert created["data"]["change_approval"] == refused()
      assert decisions_on(f_edited("add-x")) == []

      again =
        ctx.k2_conn |> upload(ctx, ctx.number, body(f_edited("add-x"))) |> json_response(200)

      assert again["data"]["change_approval"] == refused()
      assert decisions_on(f_edited("add-x")) == []

      # A first upload of an edited file with digests computed from it.
      reworded =
        String.replace(f3("add-x"), "an audit entry.\n\n### 2", "one audit entry.\n\n### 2")

      assert reworded != f3("add-x")
      fresh = ctx.k2_conn |> upload(ctx, ctx.number, body(reworded)) |> json_response(201)
      assert fresh["data"]["change_approval"] == refused()
      assert decisions_on(reworded) == []
    end

    test "a set that only adds scenarios but sends a digest that does not match is not credited",
         ctx do
      sections =
        Enum.map(digests_of(f3("add-x")), fn
          %{"id" => "2"} = two -> %{two | "sha256" => sha256_hex(@s2)}
          other -> other
        end)

      created =
        ctx.k2_conn |> upload(ctx, ctx.number, body(f3("add-x"), sections)) |> json_response(201)

      assert created["data"]["change_approval"] == refused()

      # A duplicate upload is judged on the digests its first upload stored.
      again = ctx.k2_conn |> upload(ctx, ctx.number, body(f3("add-x"))) |> json_response(200)
      assert again["data"]["change_approval"] == refused()
      assert decisions_on(f3("add-x")) == []
    end

    test "a wrong digest on only the added scenario is not credited", ctx do
      sections =
        Enum.map(digests_of(f3("add-x")), fn
          %{"id" => "3"} = three -> %{three | "sha256" => sha256_hex(@s4)}
          other -> other
        end)

      created =
        ctx.k2_conn |> upload(ctx, ctx.number, body(f3("add-x"), sections)) |> json_response(201)

      assert created["data"]["change_approval"] == refused()
      assert decisions_on(f3("add-x")) == []
    end

    test "a file that adds no scenario is credited whatever section digests it stored", ctx do
      requoted =
        String.replace(
          f("add-x"),
          ~s(name: "Export of an empty list"),
          ~s(name: 'Export of an empty list')
        )

      trailing = f("add-x") <> "\n"
      stale = digests_of(f("add-x"))
      empty = Enum.map(stale, &%{&1 | "sha256" => sha256_hex("")})

      for {content, sections} <- [{requoted, empty}, {trailing, stale}] do
        assert content != f("add-x")

        response =
          ctx.k2_conn |> upload(ctx, ctx.number, body(content, sections)) |> json_response(201)

        assert response["data"]["change_approval"] == %{"recorded" => true, "added" => []}
        assert [%{change_version: 1, added_scenarios: []}] = decisions_on(content)
      end
    end

    test "scenario 4: a demoted scenario, a changed intro or a changed specs value is not credited",
         ctx do
      demoted =
        file("add-x", [e1("should"), e2(), e3()], [
          String.replace(@s1, "(Must)", "(Should)"),
          @s2 <> "\n",
          @s3
        ])

      intro = String.replace(f3("add-x"), "exports.\n", "exports. Check the logs too.\n")
      specs = file("add-x", [e1(), e2(), e3()], [@s1, @s2 <> "\n", @s3], "0123456789abcdef")

      for content <- [demoted, intro, specs] do
        response = ctx.k2_conn |> upload(ctx, ctx.number, body(content)) |> json_response(201)
        assert response["data"]["change_approval"] == refused()
        assert decisions_on(content) == []
      end
    end

    test "scenario 5: an added scenario outside the approved deltas is not credited", ctx do
      bare = file("add-x", [e1(), e2(), e3(:none)], [@s1, @s2 <> "\n", @s3])
      fast = file("add-x", [e1(), e2(), e3("Export is fast")], [@s1, @s2 <> "\n", @s3])

      for content <- [bare, fast] do
        response = ctx.k2_conn |> upload(ctx, ctx.number, body(content)) |> json_response(201)
        assert response["data"]["change_approval"] == refused()
        assert decisions_on(content) == []
      end
    end

    test "scenario 7: a second addition is measured against the approved version", ctx do
      first = ctx.k2_conn |> upload(ctx, ctx.number, body(f3("add-x"))) |> json_response(201)
      assert first["data"]["change_approval"] == %{"recorded" => true, "added" => ["3"]}

      second = ctx.k2_conn |> upload(ctx, ctx.number, body(f34("add-x"))) |> json_response(201)
      assert second["data"]["change_approval"] == %{"recorded" => true, "added" => ["3", "4"]}

      assert [%{change_version: 1, added_scenarios: ["3", "4"]}] = decisions_on(f34("add-x"))
    end

    test "scenario 8: a set the check refuses is still stored", ctx do
      created =
        ctx.k2_conn |> upload(ctx, ctx.number, body(f_edited("add-x"))) |> json_response(201)

      assert created["data"]["change_approval"] == refused()

      listed =
        ctx.sk_conn
        |> get(cr_path(ctx.project.slug, ctx.number, "/scenario-sets"))
        |> json_response(200)

      digest = sha256_hex(f_edited("add-x"))
      assert Enum.any?(listed["data"]["intent"]["versions"], &(&1["digest"] == digest))

      stored = Repo.get_by!(Version, digest: digest)
      assert stored.content == f_edited("add-x")
      assert Enum.map(Version.scenarios(stored), & &1.id) == ["1", "2", "3"]
      assert stored.sections == digests_of(f_edited("add-x"))
    end

    test "a credited set with additions stays credited after the policy moves to other_member",
         ctx do
      ctx.k2_conn |> upload(ctx, ctx.number, body(f3("add-x"))) |> json_response(201)
      approver!(ctx, "other_member")

      again = ctx.k2_conn |> upload(ctx, ctx.number, body(f3("add-x"))) |> json_response(200)
      assert again["data"]["change_approval"] == %{"recorded" => true, "added" => ["3"]}
      assert again["data"]["approved"] == true
    end

    test "a change approval recorded before added existed reads added as an empty list", ctx do
      ctx.k2_conn |> upload(ctx, ctx.number, body(f("add-x"))) |> json_response(201)
      Repo.update_all(Decision, set: [added_scenarios: nil])

      assert [%{"change" => %{"id" => "add-x", "version" => 1, "added" => []}}] =
               shown(ctx, ctx.number, 1)["data"]["decisions"]

      again = ctx.k2_conn |> upload(ctx, ctx.number, body(f("add-x"))) |> json_response(200)
      assert again["data"]["change_approval"] == %{"recorded" => true, "added" => []}
    end
  end

  # Scenario 13: under `approver`, only exact files are credited, the
  # archive push still takes additions, and `set_approver` approves the
  # added set through the normal set approval.
  defp additions_need_their_own_approval(ctx, id, set_approver) do
    added = ctx.k2_conn |> upload(ctx, ctx.number, body(f3(id))) |> json_response(201)
    assert added["data"]["change_approval"] == refused()
    assert decisions_on(f3(id)) == []

    exact = ctx.k2_conn |> upload(ctx, ctx.number, body(f(id))) |> json_response(201)
    assert exact["data"]["change_approval"] == %{"recorded" => true, "added" => []}

    # Archiving approves nothing, so the policy does not narrow it.
    start!(ctx, id)
    stored = ctx |> archive(id, f3(id), 1) |> json_response(201)
    assert %{"version" => 2, "archived" => true, "state" => "in_progress"} = stored["data"]

    current = ctx.k2_conn |> upload(ctx, ctx.number, body(f3(id))) |> json_response(201)
    assert current["data"]["change_approval"] == refused()
    assert decisions_on(f3(id)) == []

    # The added set is approved through the normal set approval.
    set_approver
    |> post_json(cr_path(ctx.project.slug, ctx.number, "/scenario-sets/intent/approvals"), %{
      "digest" => sha256_hex(f3(id))
    })
    |> json_response(201)

    approver!(ctx, "any")
    version = shown(ctx, ctx.number, current["data"]["version"])["data"]
    assert version["approved"] == true
    assert [%{"decision" => "approve", "channel" => "cli"}] = version["decisions"]
  end

  describe "scenario 13: under scenarios.approver other_member" do
    setup ctx do
      approver!(ctx, "other_member")
      %{number: approved_change!(ctx, "add-y", f("add-y"), ctx.sk_conn, ctx.mate_conn)}
    end

    test "only exact files are credited, and the archive push still takes additions", ctx do
      additions_need_their_own_approval(ctx, "add-y", ctx.mate_conn)
    end
  end

  describe "scenario 13: under scenarios.approver admin" do
    setup ctx do
      approver!(ctx, "admin")
      %{number: approved_change!(ctx, "add-z", f("add-z"), ctx.sk_conn, ctx.sk_conn)}
    end

    test "only exact files are credited, and the archive push still takes additions", ctx do
      additions_need_their_own_approval(ctx, "add-z", ctx.sk_conn)
    end
  end
end
