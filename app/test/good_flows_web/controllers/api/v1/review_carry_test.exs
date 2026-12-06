defmodule GoodFlowsWeb.Api.V1.ReviewCarryTest do
  @moduledoc """
  Answers carry to a new head whose `diff.patch_id` equals the previous
  head's (change-request-review "Answers carry to a head with an
  identical diff") or whose commits since the previous head touch only
  goodflows docs and ignored paths ("Answers carry across commits that
  touch only goodflows docs and ignored paths"), and the optional
  `diff.patch_id` of `git-facts/1`.
  """
  use GoodFlowsWeb.ConnCase, async: true

  import Ecto.Query
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.GradingFixtures
  import GoodFlows.ReviewFixtures
  import GoodFlows.SpryFixtures

  alias GoodFlows.Accounts.ApiKey
  alias GoodFlows.ChangeRequests.{ChangeRequest, GitFacts}
  alias GoodFlows.Repo
  alias GoodFlows.Review
  alias GoodFlows.Review.{Answer, Task}

  setup :api_setup

  @p String.duplicate("a1", 20)
  @q String.duplicate("b2", 20)

  @left_open [
    %{"risk" => "slow", "location" => "lib/a.ex", "affected" => "ops"},
    %{"risk" => "racy", "location" => "lib/b.ex", "affected" => "ops"}
  ]

  setup ctx do
    slug = project_fixture(ctx.account).slug
    _ = create_cr(ctx.sk_conn, slug)
    %{slug: slug}
  end

  defp open_claims(left_open \\ @left_open), do: %{"cr" => 1, "left_open" => left_open}

  # H1 with patch id P, its claims, and both open items approved by member T
  # (the member key). Returns the two items and T's answers.
  defp approved_at_h1!(ctx) do
    facts!(ctx.sk_conn, ctx.slug, 1, sha(1), patch_id: @p)
    claims!(ctx.sk_conn, ctx.slug, 1, sha(1), open_claims())
    items = items(packet(ctx.sk_conn, ctx.slug, 1), "open_item")
    assert length(items) == 2

    answers =
      for item <- items do
        ctx.member_sk_conn
        |> answer(ctx.slug, 1, item["id"], %{"head" => sha(1), "answer" => "approve"})
        |> json_response(201)
        |> Map.fetch!("data")
      end

    assert verdict(ctx.sk_conn, ctx.slug, 1)["review"]["cleared"] == 2
    {items, answers}
  end

  # H2 merges the target into H1: its commits include H1 and its merge base moved.
  defp merged_facts(opts) do
    files = [file("lib/a.ex")]
    doc = git_facts(sha(2), Keyword.merge([merge_base: sha(0x10), files: files], opts))

    commits = [
      %{"sha" => sha(1), "parents" => [sha(0)], "changed_files" => files},
      %{"sha" => sha(2), "parents" => [sha(1), sha(0x10)], "changed_files" => files}
    ]

    %{doc | "commits" => commits}
  end

  defp report!(ctx, doc, status \\ 201) do
    ctx.sk_conn
    |> post_json(cr_path(ctx.slug, 1, "/git-facts"), doc)
    |> json_response(status)
  end

  defp by_id(packet), do: Map.new(packet["items"], &{&1["id"], &1})

  describe "scenario 1: approvals carry after a clean merge of the target" do
    test "both items carry, credited to T, naming their source and the pushing key", ctx do
      {items, [first, second]} = approved_at_h1!(ctx)
      %{"data" => earlier, "next_cursor" => cursor} = events(ctx.sk_conn, ctx.slug)

      report!(ctx, merged_facts(patch_id: @p))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())

      packet = packet(ctx.sk_conn, ctx.slug, 1)
      assert packet["head"] == sha(2)
      current = by_id(packet)
      member_user_id = first["answered_by"]["user_id"]
      member_key_id = first["answered_by"]["key_id"]

      for {item, original} <- Enum.zip(items, [first, second]) do
        answer = current[item["id"]]["answer"]

        assert %{
                 "answer" => "approve",
                 "head" => head,
                 "channel" => "carried",
                 "answered_by" => %{"user_id" => ^member_user_id, "key_id" => ^member_key_id},
                 "carried_from" => carried_from
               } = answer

        assert head == sha(2)

        assert carried_from == %{
                 "answer_id" => original["id"],
                 "head" => sha(1),
                 "answered_at" => original["inserted_at"],
                 "push_key_id" => ctx.sk_key.id
               }
      end

      verdict = verdict(ctx.sk_conn, ctx.slug, 1)
      assert verdict["head"] == sha(2)
      assert verdict["review"]["cleared"] == 2
      assert verdict["review"]["items"] == 2

      recorded =
        events(ctx.sk_conn, ctx.slug, %{"after" => cursor})["data"]
        |> Enum.filter(&(&1["type"] == "answer_recorded"))

      assert length(recorded) == 2

      for event <- recorded do
        assert %{"head" => head, "answer" => "approve", "carried_from_head" => from} =
                 event["data"]

        assert {head, from} == {sha(2), sha(1)}

        assert Map.has_key?(event["data"], "reapplied_from_head")
        assert event["data"]["reapplied_from_head"] == nil

        assert event["actor"] == %{
                 "user_id" => Repo.preload(ctx.sk_key, :account_user).account_user.user_id,
                 "key_id" => ctx.sk_key.id,
                 "channel" => "carried"
               }
      end

      # The H1 events keep the channel they were recorded with.
      originals = Enum.filter(earlier, &(&1["type"] == "answer_recorded"))
      assert length(originals) == 2

      assert Enum.all?(
               originals,
               &(&1["actor"] == %{
                   "user_id" => member_user_id,
                   "key_id" => member_key_id,
                   "channel" => "cli"
                 })
             )
    end

    test "an answer not carried has carried_from null, and so has its event", ctx do
      {_items, [first, _second]} = approved_at_h1!(ctx)
      assert first["carried_from"] == nil
      assert first["channel"] == "cli"

      [event | _] =
        events(ctx.sk_conn, ctx.slug)["data"]
        |> Enum.filter(&(&1["type"] == "answer_recorded"))

      assert Map.has_key?(event["data"], "carried_from_head")
      assert event["data"]["carried_from_head"] == nil
    end

    test "an answer carried twice keeps the original time and names the head it came from",
         ctx do
      {[item | _], [first | _]} = approved_at_h1!(ctx)
      report!(ctx, merged_facts(patch_id: @p))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())

      doc = git_facts(sha(3), patch_id: @p, merge_base: sha(0x11))

      doc = %{
        doc
        | "commits" => [
            %{"sha" => sha(3), "parents" => [sha(0x11)], "changed_files" => [file("lib/a.ex")]}
          ]
      }

      report!(ctx, doc)
      claims!(ctx.sk_conn, ctx.slug, 1, sha(3), open_claims())

      answer = by_id(packet(ctx.sk_conn, ctx.slug, 1))[item["id"]]["answer"]
      assert answer["head"] == sha(3)
      assert answer["answered_by"]["user_id"] == first["answered_by"]["user_id"]
      assert answer["carried_from"]["head"] == sha(2)
      assert answer["carried_from"]["answered_at"] == first["inserted_at"]
    end

    test "a carry after the pushing key was deleted names no push key", ctx do
      {[item | _], [first | _]} = approved_at_h1!(ctx)
      cursor = events(ctx.sk_conn, ctx.slug)["next_cursor"]

      pusher_au = Repo.get!(GoodFlows.Accounts.AccountUser, ctx.sk_key.account_user_id)

      {push_key, push_sk} =
        GoodFlows.AccountsFixtures.api_key_fixture(pusher_au, %{type: :private})

      push_sk
      |> api_conn()
      |> post_json(cr_path(ctx.slug, 1, "/git-facts"), merged_facts(patch_id: @p))
      |> json_response(201)

      Repo.delete!(push_key)
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())

      answer = by_id(packet(ctx.sk_conn, ctx.slug, 1))[item["id"]]["answer"]
      assert answer["channel"] == "carried"
      assert answer["answered_by"]["user_id"] == first["answered_by"]["user_id"]
      assert answer["carried_from"]["head"] == sha(1)
      assert answer["carried_from"]["push_key_id"] == nil

      [event | _] =
        events(ctx.sk_conn, ctx.slug, %{"after" => cursor})["data"]
        |> Enum.filter(&(&1["type"] == "answer_recorded"))

      assert event["data"]["carried_from_head"] == sha(1)
      assert event["actor"]["key_id"] == nil
    end
  end

  describe "scenario 2: a changed diff resets every item" do
    test "same ids, no answers, needs_review with 0 cleared", ctx do
      {items, _answers} = approved_at_h1!(ctx)

      report!(ctx, merged_facts(patch_id: @q))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())

      packet = packet(ctx.sk_conn, ctx.slug, 1)

      assert Enum.sort(Enum.map(packet["items"], & &1["id"])) ==
               Enum.sort(Enum.map(items, & &1["id"]))

      assert Enum.all?(packet["items"], &(&1["answer"] == nil))

      verdict = verdict(ctx.sk_conn, ctx.slug, 1)
      assert verdict["state"] == "needs_review"
      assert verdict["review"]["cleared"] == 0
    end

    test "an earlier head reported again counts its own answers again", ctx do
      {_items, _answers} = approved_at_h1!(ctx)
      report!(ctx, merged_facts(patch_id: @q))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())

      report!(ctx, git_facts(sha(1), patch_id: @p), 200)
      packet = packet(ctx.sk_conn, ctx.slug, 1)
      assert Enum.all?(packet["items"], &(&1["answer"]["head"] == sha(1)))
      assert Enum.all?(packet["items"], &(&1["answer"]["channel"] == "cli"))
      assert verdict(ctx.sk_conn, ctx.slug, 1)["review"]["cleared"] == 2
    end
  end

  describe "scenario 3: a changed item does not carry" do
    test "an open item whose location changed has no answer; the other carries", ctx do
      {[first, second], _answers} = approved_at_h1!(ctx)

      [entry, other] = @left_open
      moved = [%{entry | "location" => "lib/moved.ex"}, other]

      report!(ctx, merged_facts(patch_id: @p))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims(moved))

      current = by_id(packet(ctx.sk_conn, ctx.slug, 1))
      assert current[first["id"]]["data"]["location"] == "lib/moved.ex"
      assert current[first["id"]]["answer"] == nil
      assert current[second["id"]]["answer"]["channel"] == "carried"
    end

    test "an answer stored before item content was recorded does not carry", ctx do
      {_items, _answers} = approved_at_h1!(ctx)
      Repo.update_all(Answer, set: [content_digest: nil])

      report!(ctx, merged_facts(patch_id: @p))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())

      assert Enum.all?(packet(ctx.sk_conn, ctx.slug, 1)["items"], &(&1["answer"] == nil))
    end

    test "an answer of a member who has left does not carry", ctx do
      {_items, _answers} = approved_at_h1!(ctx)
      Repo.update_all(Answer, set: [account_user_id: nil])

      report!(ctx, merged_facts(patch_id: @p))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())

      assert Enum.all?(packet(ctx.sk_conn, ctx.slug, 1)["items"], &(&1["answer"] == nil))
    end

    test "nothing carries from a previous head with no facts for the current target", ctx do
      {_items, _answers} = approved_at_h1!(ctx)

      _ =
        ctx.sk_conn
        |> post_json(cr_path(ctx.slug, 1, "/retarget"), %{"target_branch" => "release"})
        |> json_response(200)

      report!(ctx, put_in(merged_facts(patch_id: @p), ["target", "branch"], "release"))

      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())
      assert Enum.all?(packet(ctx.sk_conn, ctx.slug, 1)["items"], &(&1["answer"] == nil))
    end
  end

  describe "scenario 9: an item that waits for the claims carries once they arrive" do
    test "the sensitive path item carries only after the claims for H2", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{
        "paths" => [%{"glob" => "app/priv/**", "outcome" => "needs_review"}]
      })

      path = "app/priv/repo/a.exs"
      files = [file(path)]

      claims = %{
        "cr" => 1,
        "decisions" => [%{"id" => "d1", "path" => path, "hunk" => "@@ -0,0 +1 @@", "note" => "n"}]
      }

      facts!(ctx.sk_conn, ctx.slug, 1, sha(1), files: files, patch_id: @p)
      claims!(ctx.sk_conn, ctx.slug, 1, sha(1), claims)
      item = item!(packet(ctx.sk_conn, ctx.slug, 1), "sensitive_path")

      _ =
        ctx.member_sk_conn
        |> answer(ctx.slug, 1, item["id"], %{"head" => sha(1), "answer" => "approve"})
        |> json_response(201)

      doc = git_facts(sha(2), files: files, patch_id: @p, merge_base: sha(0x10))
      report!(ctx, doc)

      assert by_id(packet(ctx.sk_conn, ctx.slug, 1))[item["id"]]["answer"] == nil

      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), claims)
      answer = by_id(packet(ctx.sk_conn, ctx.slug, 1))[item["id"]]["answer"]
      assert %{"answer" => "approve", "channel" => "carried"} = answer
      assert answer["carried_from"]["head"] == sha(1)
    end

    test "nothing carries before the claims for H2, even when no claim touches the item",
         ctx do
      policy!(ctx.sk_conn, ctx.slug, %{
        "paths" => [%{"glob" => "app/priv/**", "outcome" => "needs_review"}]
      })

      files = [file("app/priv/repo/a.exs")]
      facts!(ctx.sk_conn, ctx.slug, 1, sha(1), files: files, patch_id: @p)
      claims!(ctx.sk_conn, ctx.slug, 1, sha(1), %{"cr" => 1})
      item = item!(packet(ctx.sk_conn, ctx.slug, 1), "sensitive_path")

      _ =
        ctx.member_sk_conn
        |> answer(ctx.slug, 1, item["id"], %{"head" => sha(1), "answer" => "approve"})
        |> json_response(201)

      report!(ctx, git_facts(sha(2), files: files, patch_id: @p, merge_base: sha(0x10)))
      assert Repo.aggregate(from(a in Answer, where: a.head == ^sha(2)), :count) == 0

      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), %{"cr" => 1})
      assert by_id(packet(ctx.sk_conn, ctx.slug, 1))[item["id"]]["answer"]["channel"] == "carried"
    end
  end

  describe "scenario 4: a report without a fingerprint carries nothing" do
    test "201, and no item has an answer at H2", ctx do
      {_items, _answers} = approved_at_h1!(ctx)

      report!(ctx, merged_facts([]), 201)
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())

      assert Enum.all?(packet(ctx.sk_conn, ctx.slug, 1)["items"], &(&1["answer"] == nil))
    end

    test "H1 without a fingerprint carries nothing to H2 with one", ctx do
      facts!(ctx.sk_conn, ctx.slug, 1, sha(1))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(1), open_claims())

      for item <- packet(ctx.sk_conn, ctx.slug, 1)["items"] do
        _ =
          ctx.member_sk_conn
          |> answer(ctx.slug, 1, item["id"], %{"head" => sha(1), "answer" => "approve"})
          |> json_response(201)
      end

      report!(ctx, merged_facts(patch_id: @p))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())

      assert Enum.all?(packet(ctx.sk_conn, ctx.slug, 1)["items"], &(&1["answer"] == nil))
    end
  end

  describe "scenario 5: a malformed fingerprint is refused" do
    test "422 on diff.patch_id naming a valid value, and the head does not change", ctx do
      facts!(ctx.sk_conn, ctx.slug, 1, sha(1))

      bad_values = [
        "abc",
        String.upcase(@p),
        nil,
        7,
        String.duplicate("a", 41),
        String.duplicate("a", 63),
        String.duplicate("a", 65),
        "g" <> String.duplicate("a", 39)
      ]

      for bad <- bad_values do
        body =
          ctx.sk_conn
          |> post_json(cr_path(ctx.slug, 1, "/git-facts"), git_facts(sha(2), patch_id: bad))
          |> json_response(422)

        assert [message] = body["errors"]["diff.patch_id"]
        assert message =~ "40 or 64 lowercase hex"
      end

      assert Repo.one!(from c in ChangeRequest, select: c.head) == sha(1)
      assert Repo.aggregate(GitFacts, :count) == 1
    end

    test "40 and 64 character fingerprints are accepted", ctx do
      report!(ctx, git_facts(sha(1), patch_id: @p))
      report!(ctx, git_facts(sha(2), patch_id: String.duplicate("c3", 32)))
    end

    test "a fingerprint added or dropped on re-report is an equal report", ctx do
      report!(ctx, git_facts(sha(3)), 201)
      report!(ctx, git_facts(sha(3), patch_id: @p), 200)

      stored =
        ctx.sk_conn |> get(cr_path(ctx.slug, 1, "/git-facts/#{sha(3)}")) |> json_response(200)

      refute Map.has_key?(stored["data"]["diff"], "patch_id")

      report!(ctx, git_facts(sha(4), patch_id: @p), 201)
      report!(ctx, git_facts(sha(4)), 200)

      stored =
        ctx.sk_conn |> get(cr_path(ctx.slug, 1, "/git-facts/#{sha(4)}")) |> json_response(200)

      assert stored["data"]["diff"]["patch_id"] == @p
    end

    test "a different fingerprint on re-report is a conflict", ctx do
      report!(ctx, git_facts(sha(3), patch_id: @p), 201)

      body =
        ctx.sk_conn
        |> post_json(cr_path(ctx.slug, 1, "/git-facts"), git_facts(sha(3), patch_id: @q))
        |> json_response(409)

      assert body["errors"]["detail"] =~ "cannot change"
      assert body["errors"]["detail"] =~ "report a new head"
    end
  end

  describe "which answers and kinds carry" do
    test "a choose answer carries with its option", ctx do
      claims = %{
        "cr" => 1,
        "questions" => [
          %{
            "id" => "q1",
            "text" => "Keep?",
            "options" => ["keep", "drop"],
            "recommendation" => "keep"
          }
        ]
      }

      facts!(ctx.sk_conn, ctx.slug, 1, sha(1), patch_id: @p)
      claims!(ctx.sk_conn, ctx.slug, 1, sha(1), claims)
      item = item!(packet(ctx.sk_conn, ctx.slug, 1), "question")

      _ =
        ctx.member_sk_conn
        |> answer(ctx.slug, 1, item["id"], %{
          "head" => sha(1),
          "answer" => "choose",
          "option" => "drop",
          "note" => "smaller"
        })
        |> json_response(201)

      report!(ctx, merged_facts(patch_id: @p))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), claims)

      answer = by_id(packet(ctx.sk_conn, ctx.slug, 1))[item["id"]]["answer"]

      assert %{
               "answer" => "choose",
               "option" => "drop",
               "note" => "smaller",
               "channel" => "carried",
               "head" => head
             } = answer

      assert head == sha(2)
    end

    test "a diff_only_set approval does not carry; the claim approval beside it does", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{"scenarios" => %{"require_approved_intent" => true}})

      claims = %{
        "cr" => 1,
        "safe_because" => [%{"fact" => "A", "location" => "lib/a.ex:1", "proof" => "pointed"}]
      }

      facts!(ctx.sk_conn, ctx.slug, 1, sha(1), patch_id: @p)
      claims!(ctx.sk_conn, ctx.slug, 1, sha(1), claims)

      _ =
        ctx.sk_conn
        |> post_json(cr_path(ctx.slug, 1, "/scenario-sets"), set_body(diff_fm(sha(9))))
        |> json_response(201)

      packet = packet(ctx.sk_conn, ctx.slug, 1)
      diff_only = item!(packet, "diff_only_set")
      claim = item!(packet, "unproven_claim")

      for item <- [diff_only, claim] do
        _ =
          ctx.member_sk_conn
          |> answer(ctx.slug, 1, item["id"], %{"head" => sha(1), "answer" => "approve"})
          |> json_response(201)
      end

      report!(ctx, merged_facts(patch_id: @p))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), claims)

      current = by_id(packet(ctx.sk_conn, ctx.slug, 1))
      assert current[diff_only["id"]]["data"] == diff_only["data"]
      assert current[diff_only["id"]]["answer"] == nil
      assert current[claim["id"]]["answer"]["channel"] == "carried"
    end
  end

  describe "items that record which run or index version produced them" do
    test "an unmapped_area approval carries across a new feature index version", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{"coverage" => %{"unmapped_areas" => "needs_review"}})
      index = %{"features" => [feature("lib", ["lib/**"])]}
      index_path = "/api/v1/projects/#{ctx.slug}/feature-index"
      _ = ctx.sk_conn |> post_json(index_path, index) |> json_response(201)

      files = [file("lib/a.ex"), file("priv/b.sql")]
      facts!(ctx.sk_conn, ctx.slug, 1, sha(1), files: files, patch_id: @p)
      claims!(ctx.sk_conn, ctx.slug, 1, sha(1), %{"cr" => 1})
      item = item!(packet(ctx.sk_conn, ctx.slug, 1), "unmapped_area")
      assert item["data"]["feature_index_version"] == 1

      _ =
        ctx.member_sk_conn
        |> answer(ctx.slug, 1, item["id"], %{"head" => sha(1), "answer" => "approve"})
        |> json_response(201)

      report!(ctx, git_facts(sha(2), files: files, patch_id: @p, merge_base: sha(0x10)))
      index = %{"features" => [feature("docs", ["docs/**"]) | index["features"]]}
      _ = ctx.sk_conn |> post_json(index_path, index) |> json_response(201)
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), %{"cr" => 1})

      current = by_id(packet(ctx.sk_conn, ctx.slug, 1))[item["id"]]
      assert current["data"]["feature_index_version"] == 2
      assert %{"answer" => "approve", "channel" => "carried"} = current["answer"]
    end

    test "a not_run approval carries across a new run with the same results", ctx do
      _ = create_cr(ctx.sk_conn, ctx.slug, %{"change_id" => "add-export", "source_branch" => "x"})
      runs = "/api/v1/projects/#{ctx.slug}/verify-runs"

      digest =
        ctx.sk_conn
        |> post_json(
          cr_path(ctx.slug, 2, "/scenario-sets"),
          set_body(intent_fm("add-export", [scenario("S1"), scenario("S3", "should")]))
        )
        |> json_response(201)
        |> get_in(["data", "digest"])

      results = [result("S1"), result("S3", "not_run")]

      post_json(ctx.sk_conn, cr_path(ctx.slug, 2, "/git-facts"), git_facts(sha(1), patch_id: @p))
      |> json_response(201)

      claims!(ctx.sk_conn, ctx.slug, 2, sha(1), %{"cr" => 2})
      first_run = run_doc(digest, "intent", sha(1), results)
      _ = ctx.sk_conn |> post_json(runs, first_run) |> json_response(201)

      item = item!(packet(ctx.sk_conn, ctx.slug, 2), "not_run")
      assert item["data"]["run_id"] == first_run["run_id"]

      _ =
        ctx.member_sk_conn
        |> answer(ctx.slug, 2, item["id"], %{"head" => sha(1), "answer" => "approve"})
        |> json_response(201)

      ctx.sk_conn
      |> post_json(cr_path(ctx.slug, 2, "/git-facts"), merged_facts(patch_id: @p))
      |> json_response(201)

      claims!(ctx.sk_conn, ctx.slug, 2, sha(2), %{"cr" => 2})
      second_run = run_doc(digest, "intent", sha(2), results)
      _ = ctx.sk_conn |> post_json(runs, second_run) |> json_response(201)

      current = by_id(packet(ctx.sk_conn, ctx.slug, 2))[item["id"]]
      assert current["data"]["run_id"] == second_run["run_id"]
      assert %{"answer" => "approve", "channel" => "carried"} = current["answer"]
    end
  end

  describe "scenario 7: rejections and requested changes do not carry" do
    test "the request_change stays at H1 with no new task; the approval carries", ctx do
      facts!(ctx.sk_conn, ctx.slug, 1, sha(1), patch_id: @p)
      claims!(ctx.sk_conn, ctx.slug, 1, sha(1), open_claims())
      [first, second] = items(packet(ctx.sk_conn, ctx.slug, 1), "open_item")

      _ =
        ctx.member_sk_conn
        |> answer(ctx.slug, 1, first["id"], %{
          "head" => sha(1),
          "answer" => "request_change",
          "note" => "fix it"
        })
        |> json_response(201)

      _ =
        ctx.member_sk_conn
        |> answer(ctx.slug, 1, second["id"], %{"head" => sha(1), "answer" => "approve"})
        |> json_response(201)

      report!(ctx, merged_facts(patch_id: @p))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())

      current = by_id(packet(ctx.sk_conn, ctx.slug, 1))
      assert current[first["id"]]["answer"] == nil
      assert current[second["id"]]["answer"]["channel"] == "carried"
      assert Repo.aggregate(Task, :count) == 1
    end
  end

  defp docs_facts(changed_files, opts \\ []) do
    parents = Keyword.get(opts, :parents, [sha(1)])
    files = [file("lib/a.ex") | changed_files]

    doc =
      case Keyword.fetch(opts, :patch_id) do
        {:ok, nil} -> git_facts(sha(2), files: files)
        {:ok, patch_id} -> git_facts(sha(2), files: files, patch_id: patch_id)
        :error -> git_facts(sha(2), files: files, patch_id: @q)
      end

    commits = [
      %{"sha" => sha(1), "parents" => [sha(0)], "changed_files" => [file("lib/a.ex")]},
      %{"sha" => sha(2), "parents" => parents, "changed_files" => changed_files}
    ]

    %{doc | "commits" => commits}
  end

  defp two_commits_facts(first, second, parents \\ [sha(0x20)]) do
    doc = docs_facts(first ++ second, parents: parents)
    [h1, h2] = doc["commits"]
    middle = %{"sha" => sha(0x20), "parents" => [sha(1)], "changed_files" => first}
    %{doc | "commits" => [h1, middle, %{h2 | "changed_files" => second}]}
  end

  defp archive,
    do: [
      file("goodflows/changes/archive/2026-12-04-x/change.md", %{
        status: "renamed",
        old_path: "goodflows/changes/x/change.md"
      }),
      file("goodflows/specs/cap/spec.md")
    ]

  defp carried_at_h2?(ctx) do
    items = packet(ctx.sk_conn, ctx.slug, 1)["items"]

    Enum.all?(
      items,
      &match?(%{"answer" => "approve", "channel" => "carried"}, &1["answer"])
    ) and Enum.all?(items, &(&1["answer"]["head"] == sha(2)))
  end

  defp none_at_h2?(ctx),
    do: Enum.all?(packet(ctx.sk_conn, ctx.slug, 1)["items"], &(&1["answer"] == nil))

  describe "docs-only commits: answers carry across commits that touch only goodflows docs" do
    test "approvals carry across an archive commit with a different patch id", ctx do
      {items, answers} = approved_at_h1!(ctx)
      state_at_h1 = verdict(ctx.sk_conn, ctx.slug, 1)["state"]

      report!(ctx, docs_facts(archive()))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())

      current = by_id(packet(ctx.sk_conn, ctx.slug, 1))

      for {item, original} <- Enum.zip(items, answers) do
        answer = current[item["id"]]["answer"]
        assert %{"answer" => "approve", "channel" => "carried"} = answer
        assert answer["head"] == sha(2)
        assert answer["answered_by"] == original["answered_by"]

        assert answer["carried_from"] == %{
                 "answer_id" => original["id"],
                 "head" => sha(1),
                 "answered_at" => original["inserted_at"],
                 "push_key_id" => ctx.sk_key.id
               }
      end

      verdict = verdict(ctx.sk_conn, ctx.slug, 1)
      assert verdict["head"] == sha(2)
      assert verdict["state"] == state_at_h1
      assert verdict["review"]["cleared"] == 2
      assert verdict["review"]["items"] == 2
    end

    test "a later commit that also touches code carries nothing", ctx do
      {_items, _answers} = approved_at_h1!(ctx)

      report!(ctx, docs_facts([file("app/lib/x.ex") | archive()]))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())

      assert none_at_h2?(ctx)
      verdict = verdict(ctx.sk_conn, ctx.slug, 1)
      assert verdict["state"] == "needs_review"
      assert verdict["review"]["cleared"] == 0
    end

    test "a merge commit carries nothing", ctx do
      {_items, _answers} = approved_at_h1!(ctx)

      report!(
        ctx,
        docs_facts([file("goodflows/specs/cap/spec.md")], parents: [sha(1), sha(0x10)])
      )

      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())
      assert none_at_h2?(ctx)
    end

    test "a commit whose parent is not the previous entry carries nothing", ctx do
      {_items, _answers} = approved_at_h1!(ctx)

      report!(ctx, docs_facts([file("goodflows/specs/cap/spec.md")], parents: [sha(0x10)]))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())
      assert none_at_h2?(ctx)
    end

    test "a moved merge base carries nothing", ctx do
      {_items, _answers} = approved_at_h1!(ctx)

      doc = docs_facts([file("goodflows/specs/cap/spec.md")])
      report!(ctx, put_in(doc, ["target", "merge_base"], sha(0x10)))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())
      assert none_at_h2?(ctx)
    end

    test "a docs commit under a review-gated paths glob carries nothing", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{
        "paths" => [%{"glob" => "goodflows/specs/**", "outcome" => "needs_review"}]
      })

      spec = file("goodflows/specs/cap/spec.md")
      facts!(ctx.sk_conn, ctx.slug, 1, sha(1), files: [spec, file("lib/a.ex")], patch_id: @p)
      claims!(ctx.sk_conn, ctx.slug, 1, sha(1), open_claims())
      items = packet(ctx.sk_conn, ctx.slug, 1)["items"]
      assert Enum.any?(items, &(&1["kind"] == "sensitive_path"))

      for item <- items do
        _ =
          ctx.member_sk_conn
          |> answer(ctx.slug, 1, item["id"], %{"head" => sha(1), "answer" => "approve"})
          |> json_response(201)
      end

      doc = docs_facts([spec])
      commits = [%{hd(doc["commits"]) | "changed_files" => [spec, file("lib/a.ex")]}]
      report!(ctx, %{doc | "commits" => commits ++ tl(doc["commits"])})
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())

      assert Repo.aggregate(from(a in Answer, where: a.head == ^sha(2)), :count) == 0
      assert none_at_h2?(ctx)
    end

    test "a paths glob with outcome ignore does not stop the carry", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{
        "paths" => [%{"glob" => "goodflows/specs/**", "outcome" => "ignore"}]
      })

      {_items, _answers} = approved_at_h1!(ctx)
      report!(ctx, docs_facts(archive()))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())
      assert carried_at_h2?(ctx)
    end

    test "a commit under the policy's evidence.ignore_paths carries", ctx do
      {_items, _answers} = approved_at_h1!(ctx)

      report!(ctx, docs_facts([file("docs/guide.txt")]))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())
      assert carried_at_h2?(ctx)
    end

    test "a goodflows docs commit outside the ignore paths carries", ctx do
      {_items, _answers} = approved_at_h1!(ctx)

      report!(ctx, docs_facts([file("goodflows/changes/x/notes.txt")]))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())
      assert carried_at_h2?(ctx)
    end

    test "a rename out of reviewed code carries nothing", ctx do
      {_items, _answers} = approved_at_h1!(ctx)

      rename =
        file("goodflows/changes/x/notes.ex", %{status: "renamed", old_path: "app/lib/x.ex"})

      report!(ctx, docs_facts([rename]))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())
      assert none_at_h2?(ctx)
    end

    test "heads without a fingerprint still carry", ctx do
      facts!(ctx.sk_conn, ctx.slug, 1, sha(1))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(1), open_claims())

      for item <- packet(ctx.sk_conn, ctx.slug, 1)["items"] do
        _ =
          ctx.member_sk_conn
          |> answer(ctx.slug, 1, item["id"], %{"head" => sha(1), "answer" => "approve"})
          |> json_response(201)
      end

      report!(ctx, docs_facts(archive(), patch_id: nil))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())
      assert carried_at_h2?(ctx)
    end

    test "a chain of two docs-only commits carries", ctx do
      {_items, _answers} = approved_at_h1!(ctx)

      report!(ctx, two_commits_facts(archive(), [file("goodflows/specs/other/spec.md")]))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())
      assert carried_at_h2?(ctx)
    end

    test "a code commit followed by a docs commit carries nothing", ctx do
      {_items, _answers} = approved_at_h1!(ctx)

      report!(
        ctx,
        two_commits_facts([file("app/lib/x.ex")], [file("goodflows/specs/cap/spec.md")])
      )

      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())
      assert none_at_h2?(ctx)
    end

    test "a merge commit after a docs commit carries nothing", ctx do
      {_items, _answers} = approved_at_h1!(ctx)

      report!(
        ctx,
        two_commits_facts(archive(), [file("goodflows/specs/other/spec.md")], [
          sha(0x20),
          sha(0x10)
        ])
      )

      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())
      assert none_at_h2?(ctx)
    end

    test "a second commit whose parent is not the first carries nothing", ctx do
      {_items, _answers} = approved_at_h1!(ctx)

      report!(
        ctx,
        two_commits_facts(archive(), [file("goodflows/specs/other/spec.md")], [sha(1)])
      )

      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())
      assert none_at_h2?(ctx)
    end

    test "a rename out of a review-gated paths glob carries nothing", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{
        "paths" => [%{"glob" => "goodflows/specs/**", "outcome" => "needs_review"}]
      })

      {_items, _answers} = approved_at_h1!(ctx)

      rename =
        file("goodflows/changes/x/spec.md", %{
          status: "renamed",
          old_path: "goodflows/specs/cap/spec.md"
        })

      report!(ctx, docs_facts([rename]))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())
      assert Repo.aggregate(from(a in Answer, where: a.head == ^sha(2)), :count) == 0
    end
  end

  describe "scenario 8: a withdrawn carried approval stays withdrawn" do
    test "a recompute after the withdrawal does not carry it again", ctx do
      {[first, _second], _answers} = approved_at_h1!(ctx)
      report!(ctx, merged_facts(patch_id: @p))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())

      change_request = Repo.one!(ChangeRequest)

      %ApiKey{account_user: member} =
        Repo.one!(
          from k in ApiKey,
            where: k.id != ^ctx.sk_key.id and k.type == :private,
            join: a in assoc(k, :account_user),
            where: a.account_id == ^ctx.account.id,
            preload: :account_user
        )

      assert {:ok, _answer} =
               Review.withdraw(
                 change_request,
                 Review.dashboard_actor(member),
                 first["id"],
                 sha(2)
               )

      _ =
        ctx.sk_conn
        |> post_json(
          "/api/v1/projects/#{ctx.slug}/workflow-runs",
          run_document(sha(2), "passed")
        )
        |> json_response(201)

      assert by_id(packet(ctx.sk_conn, ctx.slug, 1))[first["id"]]["answer"] == nil
      assert verdict(ctx.sk_conn, ctx.slug, 1)["review"]["cleared"] == 1
    end
  end

  describe "blob on git facts file entries" do
    @x String.duplicate("d4", 20)
    @y String.duplicate("e5", 20)

    defp with_blobs(doc, blob) do
      add = fn files ->
        Enum.map(files, &if(&1["status"] == "deleted", do: &1, else: Map.put(&1, "blob", blob)))
      end

      doc
      |> update_in(["diff", "files"], add)
      |> update_in(["commits", Access.all(), "changed_files"], add)
    end

    defp refused!(ctx, doc) do
      ctx.sk_conn
      |> post_json(cr_path(ctx.slug, 1, "/git-facts"), doc)
      |> json_response(422)
      |> Map.fetch!("errors")
    end

    test "QA 4: blob is accepted on file entries and refused on deleted ones", ctx do
      report!(ctx, with_blobs(git_facts(sha(1)), @x), 201)
      report!(ctx, with_blobs(git_facts(sha(2)), String.duplicate("c3", 32)), 201)

      for bad <- ["ABC", String.upcase(@x), String.duplicate("a", 41), nil, 7] do
        doc = put_in(git_facts(sha(3)), ["diff", "files", Access.at(0), "blob"], bad)
        assert [message] = refused!(ctx, doc)["diff.files[0].blob"]
        assert message =~ "40 or 64 lowercase hex"
      end

      deleted = file("lib/gone.ex", status: "deleted", blob: @x)
      doc = git_facts(sha(3), files: [file("lib/a.ex"), deleted])
      doc = update_in(doc, ["diff", "files"], &[hd(&1)])
      errors = refused!(ctx, doc)
      assert [message] = errors["commits[0].changed_files[1].blob"]
      assert message =~ "deleted"
      assert Map.keys(errors) == ["commits[0].changed_files[1].blob"]

      mode = put_in(git_facts(sha(3)), ["diff", "files", Access.at(0), "mode"], "100644")
      assert refused!(ctx, mode) == %{"diff.files[0]" => ["has an unknown field"]}

      assert Repo.one!(from c in ChangeRequest, select: c.head) == sha(2)
      assert Repo.aggregate(GitFacts, :count) == 2
    end

    test "QA 5: a re-report that only adds or drops blobs is equal", ctx do
      doc = git_facts(sha(1), files: [file("lib/a.ex"), file("lib/b.ex", status: "deleted")])
      report!(ctx, doc, 201)
      report!(ctx, with_blobs(doc, @x), 200)

      stored =
        ctx.sk_conn |> get(cr_path(ctx.slug, 1, "/git-facts/#{sha(1)}")) |> json_response(200)

      assert Map.take(stored["data"], ~w(diff commits)) == Map.take(doc, ~w(diff commits))

      report!(ctx, with_blobs(git_facts(sha(2), patch_id: @p), @x), 201)
      report!(ctx, git_facts(sha(2)), 200)

      stored =
        ctx.sk_conn |> get(cr_path(ctx.slug, 1, "/git-facts/#{sha(2)}")) |> json_response(200)

      assert Map.take(stored["data"], ~w(diff commits)) ==
               Map.take(with_blobs(git_facts(sha(2), patch_id: @p), @x), ~w(diff commits))

      body =
        ctx.sk_conn
        |> post_json(cr_path(ctx.slug, 1, "/git-facts"), with_blobs(git_facts(sha(2)), @y))
        |> json_response(409)

      assert body["errors"]["detail"] =~ "cannot change"
      assert Repo.aggregate(GitFacts, :count) == 2
    end
  end

  describe "review.carry unchanged_items: answers carry when the item did not change" do
    @blob_x String.duplicate("d4", 20)
    @blob_y String.duplicate("e5", 20)

    @door_claims %{
      "cr" => 1,
      "door" => "one_way",
      "left_open" => [%{"risk" => "slow", "location" => "lib/a.ex:10", "affected" => "ops"}]
    }

    defp unchanged_items!(ctx, settings \\ %{}, previous \\ 0),
      do:
        policy!(
          ctx.sk_conn,
          ctx.slug,
          Map.merge(%{"review" => %{"carry" => "unchanged_items"}}, settings),
          previous
        )

    defp patch(n),
      do: String.duplicate("c", 38) <> String.pad_leading(Integer.to_string(n), 2, "0")

    # Head `n` whose commits are `entries` ({sha number, parent numbers,
    # changed files}); diff.files lists lib/a.ex (with `:blob`) and `:extra`.
    defp head_doc(n, entries, opts \\ []) do
      a = if blob = opts[:blob], do: file("lib/a.ex", blob: blob), else: file("lib/a.ex")
      files = Keyword.get(opts, :files, [a | Keyword.get(opts, :extra, [])])

      doc =
        git_facts(sha(n),
          files: files,
          patch_id: patch(n),
          merge_base: Keyword.get(opts, :merge_base, sha(0))
        )

      commits =
        for {s, parents, changed} <- entries,
            do: %{
              "sha" => sha(s),
              "parents" => Enum.map(parents, &sha/1),
              "changed_files" => changed
            }

      %{doc | "commits" => commits}
    end

    defp h1_entry, do: {1, [0], [file("lib/a.ex")]}
    defp b_entry(n, parent), do: {n, [parent], [file("lib/b.ex")]}

    defp approve!(ctx, item, head) do
      ctx.member_sk_conn
      |> answer(ctx.slug, 1, item["id"], %{"head" => head, "answer" => "approve"})
      |> json_response(201)
      |> Map.fetch!("data")
    end

    # H1 with the open item at lib/a.ex:10 and the one_way_door item.
    defp door_h1!(ctx, opts \\ []) do
      report!(ctx, head_doc(1, [h1_entry()], opts))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(1), @door_claims)
      packet = packet(ctx.sk_conn, ctx.slug, 1)
      {item!(packet, "open_item"), item!(packet, "one_way_door")}
    end

    defp head!(ctx, doc, claims \\ @door_claims) do
      report!(ctx, doc)
      claims!(ctx.sk_conn, ctx.slug, 1, doc["head"], claims)
      by_id(packet(ctx.sk_conn, ctx.slug, 1))
    end

    defp h2_unrelated, do: head_doc(2, [h1_entry(), b_entry(2, 1)], extra: [file("lib/b.ex")])

    defp member_actor(ctx) do
      %ApiKey{account_user: member} =
        Repo.one!(
          from k in ApiKey,
            where: k.id != ^ctx.sk_key.id and k.type == :private,
            join: a in assoc(k, :account_user),
            where: a.account_id == ^ctx.account.id,
            preload: :account_user
        )

      Review.dashboard_actor(member)
    end

    def facts_query(_event, _measurements, metadata, {test, id, head}) do
      if self() == test and metadata.source == "change_request_git_facts" and
           head in List.flatten(metadata.params),
         do: send(test, {id, :load})
    end

    # How many queries on the git facts table with `head` among their
    # parameters `fun` runs in this process.
    defp facts_loads(head, fun) do
      id = {__MODULE__, make_ref()}

      :telemetry.attach(
        id,
        [:good_flows, :repo, :query],
        &__MODULE__.facts_query/4,
        {self(), id, head}
      )

      try do
        fun.()

        Stream.repeatedly(fn -> receive do: ({^id, :load} -> 1), after: (0 -> nil) end)
        |> Enum.take_while(& &1)
        |> length()
      after
        :telemetry.detach(id)
      end
    end

    test "QA 1: both items carry after a fix in another file", ctx do
      unchanged_items!(ctx)
      {open, door} = door_h1!(ctx)
      originals = for item <- [open, door], do: {item, approve!(ctx, item, sha(1))}

      current = head!(ctx, h2_unrelated())

      for {item, original} <- originals do
        assert %{"answer" => "approve", "channel" => "carried"} =
                 answer = current[item["id"]]["answer"]

        assert answer["head"] == sha(2)
        assert answer["answered_by"] == original["answered_by"]

        assert answer["carried_from"] == %{
                 "answer_id" => original["id"],
                 "head" => sha(1),
                 "answered_at" => original["inserted_at"],
                 "push_key_id" => ctx.sk_key.id
               }
      end

      review = verdict(ctx.sk_conn, ctx.slug, 1)["review"]
      assert {review["cleared"], review["items"]} == {2, 2}
    end

    test "a recompute loads the git facts of an answered head once", ctx do
      unchanged_items!(ctx)
      {open, door} = door_h1!(ctx)
      for item <- [open, door], do: approve!(ctx, item, sha(1))
      report!(ctx, h2_unrelated())

      # The recompute the claims for H2 start runs every carry route. H1 is
      # both the previous head and the head both answers were given at, so
      # every route together may query H1's git facts row once.
      loads =
        facts_loads(sha(1), fn -> claims!(ctx.sk_conn, ctx.slug, 1, sha(2), @door_claims) end)

      current = by_id(packet(ctx.sk_conn, ctx.slug, 1))
      assert current[open["id"]]["answer"]["channel"] == "carried"
      assert current[door["id"]]["answer"]["channel"] == "carried"
      assert loads == 1
    end

    test "QA 2: nothing carries this way under the default policy", ctx do
      {open, door} = door_h1!(ctx)
      for item <- [open, door], do: approve!(ctx, item, sha(1))

      current = head!(ctx, h2_unrelated())
      assert current[open["id"]]["answer"] == nil
      assert current[door["id"]]["answer"] == nil
      assert verdict(ctx.sk_conn, ctx.slug, 1)["review"]["cleared"] == 0
    end

    test "D7: the policy write that sets unchanged_items carries at once; switching back keeps it",
         ctx do
      {open, door} = door_h1!(ctx)
      for item <- [open, door], do: approve!(ctx, item, sha(1))
      current = head!(ctx, h2_unrelated())
      assert current[open["id"]]["answer"] == nil

      unchanged_items!(ctx)
      current = by_id(packet(ctx.sk_conn, ctx.slug, 1))
      assert current[open["id"]]["answer"]["channel"] == "carried"
      assert current[door["id"]]["answer"]["channel"] == "carried"
      assert verdict(ctx.sk_conn, ctx.slug, 1)["review"]["cleared"] == 2

      policy!(ctx.sk_conn, ctx.slug, %{"review" => %{"carry" => "identical_diff"}}, 1)
      current = by_id(packet(ctx.sk_conn, ctx.slug, 1))
      assert current[open["id"]]["answer"]["channel"] == "carried"
      assert verdict(ctx.sk_conn, ctx.slug, 1)["review"]["cleared"] == 2
    end

    test "QA 3: an item whose file changed does not carry; the door item does", ctx do
      unchanged_items!(ctx)
      {open, door} = door_h1!(ctx)
      for item <- [open, door], do: approve!(ctx, item, sha(1))

      current = head!(ctx, head_doc(2, [h1_entry(), {2, [1], [file("lib/a.ex")]}]))
      assert current[open["id"]]["answer"] == nil
      assert %{"answer" => "approve", "channel" => "carried"} = current[door["id"]]["answer"]
    end

    test "QA 4: after a merge of the target, equal blobs carry", ctx do
      unchanged_items!(ctx)
      {open, _door} = door_h1!(ctx, blob: @blob_x)
      approve!(ctx, open, sha(1))

      merge = {2, [1, 0x10], [file("lib/a.ex")]}
      current = head!(ctx, head_doc(2, [h1_entry(), merge], blob: @blob_x, merge_base: sha(0x10)))
      assert %{"answer" => "approve", "channel" => "carried"} = current[open["id"]]["answer"]
      assert current[open["id"]]["answer"]["carried_from"]["head"] == sha(1)
    end

    test "QA 4: after a merge of the target, missing blobs do not carry", ctx do
      unchanged_items!(ctx)
      {open, _door} = door_h1!(ctx)
      approve!(ctx, open, sha(1))

      merge = {2, [1, 0x10], [file("lib/a.ex")]}
      current = head!(ctx, head_doc(2, [h1_entry(), merge], merge_base: sha(0x10)))
      assert current[open["id"]]["answer"] == nil
    end

    test "different blobs mean the file changed, whatever the commits say", ctx do
      unchanged_items!(ctx)
      {open, _door} = door_h1!(ctx, blob: @blob_x)
      approve!(ctx, open, sha(1))

      current = head!(ctx, head_doc(2, [h1_entry(), b_entry(2, 1)], blob: @blob_y))
      assert current[open["id"]]["answer"] == nil
    end

    test "a side branch listed before the answered head breaks the chain", ctx do
      unchanged_items!(ctx)
      {open, _door} = door_h1!(ctx)
      approve!(ctx, open, sha(1))

      current = head!(ctx, head_doc(2, [h1_entry(), b_entry(2, 0x30)]))
      assert current[open["id"]]["answer"] == nil
    end

    test "a path no commit or diff entry names counts as changed", ctx do
      unchanged_items!(ctx)
      {open, _door} = door_h1!(ctx)
      approve!(ctx, open, sha(1))

      doc = head_doc(2, [{1, [0], [file("lib/c.ex")]}, b_entry(2, 1)], files: [file("lib/b.ex")])
      current = head!(ctx, doc)
      assert current[open["id"]]["answer"] == nil
    end

    test "QA 5: a withdrawn carried answer does not come back at the next head", ctx do
      unchanged_items!(ctx)
      {open, _door} = door_h1!(ctx)
      approve!(ctx, open, sha(1))
      assert head!(ctx, h2_unrelated())[open["id"]]["answer"]["channel"] == "carried"

      assert {:ok, _} =
               Review.withdraw(Repo.one!(ChangeRequest), member_actor(ctx), open["id"], sha(2))

      doc = head_doc(3, [h1_entry(), b_entry(2, 1), b_entry(3, 2)], extra: [file("lib/b.ex")])
      current = head!(ctx, doc)
      assert current[open["id"]]["answer"] == nil
    end

    test "QA 5: a request_change does not carry", ctx do
      unchanged_items!(ctx)
      {open, _door} = door_h1!(ctx)

      ctx.member_sk_conn
      |> answer(ctx.slug, 1, open["id"], %{
        "head" => sha(1),
        "answer" => "request_change",
        "note" => "fix it"
      })
      |> json_response(201)

      assert head!(ctx, h2_unrelated())[open["id"]]["answer"] == nil
      assert Repo.aggregate(Task, :count) == 1
    end

    test "an answer replaced at a later head does not carry from the earlier one", ctx do
      unchanged_items!(ctx)
      {open, _door} = door_h1!(ctx)
      approve!(ctx, open, sha(1))
      report!(ctx, head_doc(2, [h1_entry(), {2, [1], [file("lib/a.ex")]}]))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), @door_claims)

      ctx.member_sk_conn
      |> answer(ctx.slug, 1, open["id"], %{
        "head" => sha(2),
        "answer" => "request_change",
        "note" => "no"
      })
      |> json_response(201)

      doc =
        head_doc(3, [h1_entry(), {2, [1], [file("lib/a.ex")]}, b_entry(3, 2)],
          extra: [file("lib/b.ex")]
        )

      assert head!(ctx, doc)[open["id"]]["answer"] == nil
    end

    test "QA 8: an answer from an older head carries once the file is restored", ctx do
      unchanged_items!(ctx)
      {open, _door} = door_h1!(ctx, blob: @blob_x)
      original = approve!(ctx, open, sha(1))

      h2 = head_doc(2, [h1_entry(), {2, [1], [file("lib/a.ex")]}], blob: @blob_y)
      assert head!(ctx, h2)[open["id"]]["answer"] == nil

      h3 = head_doc(3, [{3, [0x10], [file("lib/a.ex")]}], blob: @blob_x, merge_base: sha(0x10))
      answer = head!(ctx, h3)[open["id"]]["answer"]
      assert %{"answer" => "approve", "channel" => "carried"} = answer
      assert answer["carried_from"]["head"] == sha(1)
      assert answer["carried_from"]["answer_id"] == original["id"]
    end

    test "QA 9: an unmapped area item does not carry when its file changed", ctx do
      unchanged_items!(ctx, %{"coverage" => %{"unmapped_areas" => "needs_review"}})
      index = %{"features" => [feature("other", ["other/**"])]}

      _ =
        ctx.sk_conn
        |> post_json("/api/v1/projects/#{ctx.slug}/feature-index", index)
        |> json_response(201)

      x = file("lib/x.ex")
      report!(ctx, head_doc(1, [{1, [0], [x]}], files: [x]))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(1), %{"cr" => 1})
      item = item!(packet(ctx.sk_conn, ctx.slug, 1), "unmapped_area")
      approve!(ctx, item, sha(1))

      current = head!(ctx, head_doc(2, [{1, [0], [x]}, {2, [1], [x]}], files: [x]), %{"cr" => 1})
      assert Map.has_key?(current, item["id"])
      assert current[item["id"]]["answer"] == nil

      mapped = file("other/z.ex")

      doc =
        head_doc(3, [{1, [0], [x]}, {2, [1], [x]}, {3, [2], [mapped]}], files: [x, mapped])

      current = head!(ctx, doc, %{"cr" => 1})
      assert current[item["id"]]["answer"] == nil

      approve!(ctx, item, sha(3))
      doc = head_doc(4, [{3, [2], [mapped]}, {4, [3], [mapped]}], files: [x, mapped])
      current = head!(ctx, doc, %{"cr" => 1})
      assert current[item["id"]]["answer"]["channel"] == "carried"
    end

    test "a renamed sensitive file with the same blob carries", ctx do
      unchanged_items!(ctx, %{
        "paths" => [%{"glob" => "app/priv/**", "outcome" => "needs_review"}]
      })

      old = file("app/priv/a.exs", blob: @blob_x)
      report!(ctx, head_doc(1, [{1, [0], [old]}], files: [old]))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(1), %{"cr" => 1})
      item = item!(packet(ctx.sk_conn, ctx.slug, 1), "sensitive_path")
      approve!(ctx, item, sha(1))

      renamed =
        file("app/priv/b.exs", %{status: "added", blob: @blob_x})

      doc = head_doc(2, [{2, [0x10], [renamed]}], files: [renamed], merge_base: sha(0x10))
      current = head!(ctx, doc, %{"cr" => 1})
      assert current[item["id"]]["answer"]["channel"] == "carried"
    end

    test "a sensitive path without a blob goes through the path check", ctx do
      unchanged_items!(ctx, %{
        "paths" => [%{"glob" => "app/priv/**", "outcome" => "needs_review"}]
      })

      m = file("app/priv/a.exs")
      report!(ctx, head_doc(1, [{1, [0], [m]}], files: [m]))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(1), %{"cr" => 1})
      item = item!(packet(ctx.sk_conn, ctx.slug, 1), "sensitive_path")
      approve!(ctx, item, sha(1))

      b = file("lib/b.ex")
      doc = head_doc(2, [{1, [0], [m]}, {2, [1], [b]}], files: [m, b])
      assert head!(ctx, doc, %{"cr" => 1})[item["id"]]["answer"]["channel"] == "carried"

      doc = head_doc(3, [{1, [0], [m]}, {2, [1], [b]}, {3, [2], [m]}], files: [m, b])
      assert head!(ctx, doc, %{"cr" => 1})[item["id"]]["answer"] == nil
    end

    test "QA 10: a carry chain keeps the original time", ctx do
      unchanged_items!(ctx)
      {open, _door} = door_h1!(ctx)
      original = approve!(ctx, open, sha(1))
      head!(ctx, h2_unrelated())

      doc = head_doc(3, [h1_entry(), b_entry(2, 1), b_entry(3, 2)], extra: [file("lib/b.ex")])
      answer = head!(ctx, doc)[open["id"]]["answer"]
      assert answer["channel"] == "carried"
      assert answer["carried_from"]["head"] == sha(2)
      assert answer["carried_from"]["answered_at"] == original["inserted_at"]
      assert answer["answered_by"] == original["answered_by"]
    end

    test "QA 7: a changed one_way_door does not carry", ctx do
      unchanged_items!(ctx)
      {open, door} = door_h1!(ctx)
      for item <- [open, door], do: approve!(ctx, item, sha(1))

      claims = Map.put(@door_claims, "door_reason", "Dropping the column loses data")
      current = head!(ctx, h2_unrelated(), claims)
      assert current[door["id"]]["answer"] == nil
      assert current[open["id"]]["answer"]["channel"] == "carried"
    end

    test "a choose answer carries with its option while the option is offered", ctx do
      unchanged_items!(ctx)

      q = %{
        "id" => "q1",
        "text" => "Keep?",
        "options" => ["keep", "drop"],
        "recommendation" => "keep"
      }

      claims = %{"cr" => 1, "questions" => [q]}
      report!(ctx, head_doc(1, [h1_entry()]))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(1), claims)
      item = item!(packet(ctx.sk_conn, ctx.slug, 1), "question")

      ctx.member_sk_conn
      |> answer(ctx.slug, 1, item["id"], %{
        "head" => sha(1),
        "answer" => "choose",
        "option" => "drop"
      })
      |> json_response(201)

      assert head!(ctx, h2_unrelated(), claims)[item["id"]]["answer"]["option"] == "drop"
    end

    test "an answer at a later head does not carry back to a head answered before", ctx do
      unchanged_items!(ctx)
      {_open, door} = door_h1!(ctx)

      ctx.member_sk_conn
      |> answer(ctx.slug, 1, door["id"], %{
        "head" => sha(1),
        "answer" => "request_change",
        "note" => "no"
      })
      |> json_response(201)

      assert head!(ctx, h2_unrelated())[door["id"]]["answer"] == nil
      approve!(ctx, door, sha(2))

      report!(ctx, head_doc(1, [h1_entry()]), 200)
      packet = packet(ctx.sk_conn, ctx.slug, 1)
      assert packet["head"] == sha(1)
      assert by_id(packet)[door["id"]]["answer"]["answer"] == "request_change"

      at_h1 =
        Repo.aggregate(
          from(a in Answer,
            where: a.item_id == ^door["id"] and a.head == ^sha(1) and is_nil(a.superseded_at)
          ),
          :count
        )

      assert at_h1 == 1
      assert verdict(ctx.sk_conn, ctx.slug, 1)["review"]["cleared"] == 0
    end

    test "an undriven feature item carries only while its files are unchanged", ctx do
      unchanged_items!(ctx, %{"coverage" => %{"undriven_features" => "needs_review"}})

      _ =
        ctx.sk_conn
        |> post_json("/api/v1/projects/#{ctx.slug}/feature-index", %{
          "features" => [feature("lib", ["lib/**"])]
        })
        |> json_response(201)

      a = file("lib/a.ex")
      other = file("other/z.ex")
      report!(ctx, head_doc(1, [{1, [0], [a]}], files: [a]))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(1), %{"cr" => 1})
      item = item!(packet(ctx.sk_conn, ctx.slug, 1), "undriven_feature")
      assert item["data"]["paths"] == ["lib/a.ex"]
      approve!(ctx, item, sha(1))

      doc = head_doc(2, [{1, [0], [a]}, {2, [1], [other]}], files: [a, other])
      assert head!(ctx, doc, %{"cr" => 1})[item["id"]]["answer"]["channel"] == "carried"

      doc = head_doc(3, [{1, [0], [a]}, {2, [1], [other]}, {3, [2], [a]}], files: [a, other])
      current = head!(ctx, doc, %{"cr" => 1})
      assert Map.has_key?(current, item["id"])
      assert current[item["id"]]["answer"] == nil
    end

    defp retarget!(ctx, branch) do
      ctx.sk_conn
      |> post_json(cr_path(ctx.slug, 1, "/retarget"), %{"target_branch" => branch})
      |> json_response(200)
    end

    defp on(doc, branch), do: put_in(doc, ["target", "branch"], branch)

    test "nothing carries this way to a head whose facts were stored as a retarget", ctx do
      {open, door} = door_h1!(ctx)
      for item <- [open, door], do: approve!(ctx, item, sha(1))
      assert head!(ctx, h2_unrelated())[open["id"]]["answer"] == nil

      retarget!(ctx, "develop")
      unchanged_items!(ctx)
      report!(ctx, on(h2_unrelated(), "develop"))

      assert Repo.get_by!(GitFacts, head: sha(2), target_branch: "develop").head_kind ==
               "retarget"

      current = by_id(packet(ctx.sk_conn, ctx.slug, 1))
      assert current[open["id"]]["answer"] == nil
      assert current[door["id"]]["answer"] == nil
    end

    test "the answered head's facts count only for the current target branch", ctx do
      unchanged_items!(ctx)
      {open, _door} = door_h1!(ctx, blob: @blob_x)
      approve!(ctx, open, sha(1))
      retarget!(ctx, "develop")

      # Only H1's facts for main give lib/a.ex a blob; on develop the
      # merge commit names it, so it counts as changed.
      merge = {2, [1, 0x10], [file("lib/a.ex")]}
      doc = head_doc(2, [h1_entry(), merge], blob: @blob_x, merge_base: sha(0x10))
      assert head!(ctx, on(doc, "develop"))[open["id"]]["answer"] == nil
    end

    test "an answer of a member who has left does not carry this way", ctx do
      unchanged_items!(ctx)
      {open, door} = door_h1!(ctx)
      for item <- [open, door], do: approve!(ctx, item, sha(1))
      Repo.update_all(Answer, set: [account_user_id: nil])

      current = head!(ctx, h2_unrelated())
      assert current[open["id"]]["answer"] == nil
      assert current[door["id"]]["answer"] == nil
    end

    test "an open item at a line range is checked by its file", ctx do
      unchanged_items!(ctx)

      claims = %{
        "cr" => 1,
        "left_open" => [%{"risk" => "slow", "location" => "lib/a.ex:10-20", "affected" => "ops"}]
      }

      report!(ctx, head_doc(1, [h1_entry()]))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(1), claims)
      open = item!(packet(ctx.sk_conn, ctx.slug, 1), "open_item")
      approve!(ctx, open, sha(1))

      assert head!(ctx, h2_unrelated(), claims)[open["id"]]["answer"]["channel"] == "carried"

      doc =
        head_doc(3, [h1_entry(), b_entry(2, 1), {3, [2], [file("lib/a.ex")]}],
          extra: [file("lib/b.ex")]
        )

      assert head!(ctx, doc, claims)[open["id"]]["answer"] == nil
    end

    test "a blob on an entry's old_path is not the path's blob", ctx do
      unchanged_items!(ctx)
      {open, _door} = door_h1!(ctx, blob: @blob_x)
      approve!(ctx, open, sha(1))

      renamed = file("lib/z.ex", %{status: "renamed", old_path: "lib/a.ex", blob: @blob_x})
      doc = head_doc(2, [h1_entry(), {2, [1], [renamed]}], files: [renamed])
      assert head!(ctx, doc)[open["id"]]["answer"] == nil
    end
  end
end
