defmodule GoodFlowsWeb.Api.V1.ReviewReapplyTest do
  @moduledoc """
  Earlier answers on packet items and their re-apply route
  (change-request-review: "Items show their latest earlier answer",
  "Earlier answers never count", "An earlier answer says whether it can be
  re-applied", "An earlier answer says what changed since", "Re-apply
  earlier answers", "Reapply is all or nothing" and "Re-applied answers
  name their source").

  T is the member key (`member_sk_conn`), M the owner key (`sk_conn`).
  """
  use GoodFlowsWeb.ConnCase, async: true

  import Ecto.Query
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.GradingFixtures
  import GoodFlows.ReviewFixtures
  import GoodFlows.SpryFixtures

  alias GoodFlows.Accounts.ApiKey
  alias GoodFlows.ChangeRequests.ChangeRequest
  alias GoodFlows.Repo
  alias GoodFlows.Review
  alias GoodFlows.Review.Answer

  setup :api_setup

  @p String.duplicate("a1", 20)
  @q String.duplicate("b2", 20)
  @r String.duplicate("c3", 20)

  @left_open [
    %{"risk" => "slow", "location" => "app/a.py:10", "affected" => "ops"},
    %{"risk" => "racy", "location" => "app/b.py:20", "affected" => "ops"}
  ]

  @h1_files [file("app/a.py"), file("app/b.py")]

  setup ctx do
    slug = project_fixture(ctx.account).slug
    _ = create_cr(ctx.sk_conn, slug)
    %{slug: slug}
  end

  defp open_claims(left_open \\ @left_open), do: %{"cr" => 1, "left_open" => left_open}

  # H1 with both open items approved by T, the first with a note. Returns
  # the two items and T's answers.
  defp approved_at_h1!(ctx, answers \\ [:approve, :approve]) do
    facts!(ctx.sk_conn, ctx.slug, 1, sha(1), files: @h1_files, patch_id: @p)
    claims!(ctx.sk_conn, ctx.slug, 1, sha(1), open_claims())
    items = items(packet(ctx.sk_conn, ctx.slug, 1), "open_item")
    assert length(items) == 2

    bodies =
      Enum.zip_with(answers, ["first looks fine", nil], fn
        :approve, nil -> %{"head" => sha(1), "answer" => "approve"}
        :approve, note -> %{"head" => sha(1), "answer" => "approve", "note" => note}
        :request_change, _ -> %{"head" => sha(1), "answer" => "request_change", "note" => "redo"}
      end)

    answers =
      for {item, body} <- Enum.zip(items, bodies) do
        ctx.member_sk_conn
        |> answer(ctx.slug, 1, item["id"], body)
        |> json_response(201)
        |> Map.fetch!("data")
      end

    {items, answers}
  end

  # A head after `from` whose commits are `from` then one commit changing
  # `changed`. `diff.files` holds both items' files, `changed` and `extra`.
  defp next_facts(head, from, changed, opts \\ []) do
    changed_files = Enum.map(changed, &file/1)
    extra = Enum.map(Keyword.get(opts, :extra, []), &file/1)
    files = Enum.uniq_by(@h1_files ++ changed_files ++ extra, & &1["path"])
    doc = git_facts(head, files: files, patch_id: Keyword.get(opts, :patch_id, @q))

    commits =
      Keyword.get(opts, :before, [
        %{"sha" => from, "parents" => [sha(0)], "changed_files" => @h1_files}
      ]) ++
        [%{"sha" => head, "parents" => [from], "changed_files" => changed_files}]

    %{doc | "commits" => commits}
  end

  defp report!(ctx, doc, status \\ 201) do
    ctx.sk_conn
    |> post_json(cr_path(ctx.slug, 1, "/git-facts"), doc)
    |> json_response(status)
  end

  defp at_h2!(ctx, changed, left_open \\ @left_open, opts \\ []) do
    report!(ctx, next_facts(sha(2), sha(1), changed, opts))
    claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims(left_open))
  end

  defp reapply(conn, slug, body),
    do: post_json(conn, cr_path(slug, 1, "/review/reapply"), body)

  defp by_id(packet), do: Map.new(packet["items"], &{&1["id"], &1})

  defp answers_at(head),
    do: Repo.aggregate(from(a in Answer, where: a.head == ^head), :count)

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

  describe "scenario 1: an item shows its earlier answer without counting it" do
    test "both items show T's answer at H1 and count 0 of 2", ctx do
      {items, [first, second]} = approved_at_h1!(ctx)

      assert Enum.all?(packet(ctx.sk_conn, ctx.slug, 1)["items"], &(&1["earlier_answer"] == nil))

      at_h2!(ctx, ["app/other.py"])
      packet = packet(ctx.sk_conn, ctx.slug, 1)
      current = by_id(packet)

      for {item, original} <- Enum.zip(items, [first, second]) do
        current_item = current[item["id"]]
        assert Map.has_key?(current_item, "earlier_answer")
        assert current_item["answer"] == nil
        earlier = current_item["earlier_answer"]

        assert Enum.sort(Map.keys(earlier)) ==
                 ~w(answer changed_since content_changed not_reapplicable_reason reapplicable)

        assert earlier["answer"] == original
        assert earlier["answer"]["head"] == sha(1)
        assert earlier["reapplicable"] == true
        assert earlier["not_reapplicable_reason"] == nil
        assert earlier["content_changed"] == false
      end

      assert current[hd(items)["id"]]["earlier_answer"]["answer"]["note"] == "first looks fine"

      verdict = verdict(ctx.sk_conn, ctx.slug, 1)
      assert verdict["state"] == "needs_review"
      assert verdict["review"]["cleared"] == 0
      assert verdict["review"]["items"] == 2
    end

    test "the most recent current answer at any other head is shown", ctx do
      {[first, _second], _answers} = approved_at_h1!(ctx)
      at_h2!(ctx, ["app/other.py"])

      later =
        ctx.member_sk_conn
        |> answer(ctx.slug, 1, first["id"], %{
          "head" => sha(2),
          "answer" => "request_change",
          "note" => "again"
        })
        |> json_response(201)
        |> Map.fetch!("data")

      doc =
        next_facts(sha(3), sha(2), ["app/other.py"],
          patch_id: @r,
          before: [
            %{"sha" => sha(1), "parents" => [sha(0)], "changed_files" => @h1_files},
            %{"sha" => sha(2), "parents" => [sha(1)], "changed_files" => [file("app/other.py")]}
          ]
        )

      report!(ctx, doc)
      claims!(ctx.sk_conn, ctx.slug, 1, sha(3), open_claims())

      earlier = by_id(packet(ctx.sk_conn, ctx.slug, 1))[first["id"]]["earlier_answer"]
      assert earlier["answer"]["id"] == later["id"]
      assert earlier["changed_since"]["commits"] == 1
    end

    test "an answer withdrawn at an earlier head is not shown", ctx do
      {[first, second], [_first_answer, second_answer]} = approved_at_h1!(ctx)

      assert {:ok, _} =
               Review.withdraw(Repo.one!(ChangeRequest), member_actor(ctx), first["id"], sha(1))

      at_h2!(ctx, ["app/other.py"])
      current = by_id(packet(ctx.sk_conn, ctx.slug, 1))

      assert current[first["id"]]["earlier_answer"] == nil
      assert current[second["id"]]["earlier_answer"]["answer"]["id"] == second_answer["id"]
    end
  end

  describe "scenario 2: changed since names the commits and whether the paths moved" do
    test "the first item's file changed and the second's did not", ctx do
      {[first, second], _answers} = approved_at_h1!(ctx)
      at_h2!(ctx, ["app/a.py"])

      current = by_id(packet(ctx.sk_conn, ctx.slug, 1))

      assert current[first["id"]]["earlier_answer"]["changed_since"] == %{
               "commits" => 1,
               "item_paths" => ["app/a.py"],
               "item_paths_changed" => true
             }

      assert current[second["id"]]["earlier_answer"]["changed_since"] == %{
               "commits" => 1,
               "item_paths" => ["app/b.py"],
               "item_paths_changed" => false
             }

      assert current[first["id"]]["earlier_answer"]["content_changed"] == false
      assert current[second["id"]]["earlier_answer"]["content_changed"] == false
    end

    test "the changed paths are the union over every later commit", ctx do
      {[first, second], _answers} = approved_at_h1!(ctx)
      h2 = next_facts(sha(2), sha(1), ["app/a.py"])
      report!(ctx, h2)

      report!(
        ctx,
        next_facts(sha(3), sha(2), ["app/other.py"], patch_id: @r, before: h2["commits"])
      )

      claims!(ctx.sk_conn, ctx.slug, 1, sha(3), open_claims())

      current = by_id(packet(ctx.sk_conn, ctx.slug, 1))

      assert current[first["id"]]["earlier_answer"]["answer"]["head"] == sha(1)

      assert current[first["id"]]["earlier_answer"]["changed_since"] == %{
               "commits" => 2,
               "item_paths" => ["app/a.py"],
               "item_paths_changed" => true
             }

      assert current[second["id"]]["earlier_answer"]["changed_since"] == %{
               "commits" => 2,
               "item_paths" => ["app/b.py"],
               "item_paths_changed" => false
             }
    end

    test "a renamed file's old path counts as changed", ctx do
      {[first, _second], _answers} = approved_at_h1!(ctx)

      doc = next_facts(sha(2), sha(1), [])

      renamed = file("app/z.py", status: "renamed", old_path: "app/a.py")
      [h1, h2] = doc["commits"]
      doc = %{doc | "commits" => [h1, %{h2 | "changed_files" => [renamed]}]}
      doc = put_in(doc, ["diff", "files"], doc["diff"]["files"] ++ [renamed])

      report!(ctx, doc)
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())

      changed_since = by_id(packet(ctx.sk_conn, ctx.slug, 1))[first["id"]]["earlier_answer"]
      assert changed_since["changed_since"]["item_paths_changed"] == true
    end

    test "a location that names no path in the git facts gives item_paths_changed null", ctx do
      {[first, _second], _answers} = approved_at_h1!(ctx)
      [entry, other] = @left_open
      at_h2!(ctx, ["app/other.py"], [%{entry | "location" => "the payments service"}, other])

      earlier = by_id(packet(ctx.sk_conn, ctx.slug, 1))[first["id"]]["earlier_answer"]

      assert earlier["changed_since"] == %{
               "commits" => 1,
               "item_paths" => ["the payments service"],
               "item_paths_changed" => nil
             }

      assert earlier["content_changed"] == true
    end

    test "a sensitive path item's paths are its matched paths", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{
        "paths" => [%{"glob" => "app/priv/**", "outcome" => "needs_review"}]
      })

      files = [file("app/priv/a.exs")]
      facts!(ctx.sk_conn, ctx.slug, 1, sha(1), files: files, patch_id: @p)
      claims!(ctx.sk_conn, ctx.slug, 1, sha(1), %{"cr" => 1})
      item = item!(packet(ctx.sk_conn, ctx.slug, 1), "sensitive_path")

      _ =
        ctx.member_sk_conn
        |> answer(ctx.slug, 1, item["id"], %{"head" => sha(1), "answer" => "approve"})
        |> json_response(201)

      doc = git_facts(sha(2), files: files ++ [file("app/other.py")], patch_id: @q)

      doc = %{
        doc
        | "commits" => [
            %{"sha" => sha(1), "parents" => [sha(0)], "changed_files" => files},
            %{"sha" => sha(2), "parents" => [sha(1)], "changed_files" => [file("app/other.py")]}
          ]
      }

      report!(ctx, doc)
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), %{"cr" => 1})

      earlier = by_id(packet(ctx.sk_conn, ctx.slug, 1))[item["id"]]["earlier_answer"]

      assert earlier["changed_since"] == %{
               "commits" => 1,
               "item_paths" => ["app/priv/a.exs"],
               "item_paths_changed" => false
             }
    end

    test "other kinds have item_paths and item_paths_changed null", ctx do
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

      facts!(ctx.sk_conn, ctx.slug, 1, sha(1), files: @h1_files, patch_id: @p)
      claims!(ctx.sk_conn, ctx.slug, 1, sha(1), claims)
      item = item!(packet(ctx.sk_conn, ctx.slug, 1), "question")

      _ =
        ctx.member_sk_conn
        |> answer(ctx.slug, 1, item["id"], %{
          "head" => sha(1),
          "answer" => "choose",
          "option" => "keep"
        })
        |> json_response(201)

      report!(ctx, next_facts(sha(2), sha(1), ["app/a.py"]))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), claims)

      earlier = by_id(packet(ctx.sk_conn, ctx.slug, 1))[item["id"]]["earlier_answer"]

      assert earlier["changed_since"] == %{
               "commits" => 1,
               "item_paths" => nil,
               "item_paths_changed" => nil
             }

      assert earlier["reapplicable"] == true
    end
  end

  describe "spec scenario: moved open item" do
    test "item_paths_changed is false and content_changed is true", ctx do
      {[first, second], _answers} = approved_at_h1!(ctx)
      [entry, other] = @left_open
      at_h2!(ctx, ["app/other.py"], [%{entry | "location" => "app/b.py:5"}, other])

      current = by_id(packet(ctx.sk_conn, ctx.slug, 1))
      moved = current[first["id"]]["earlier_answer"]
      assert moved["changed_since"]["item_paths"] == ["app/b.py"]
      assert moved["changed_since"]["item_paths_changed"] == false
      assert moved["content_changed"] == true
      assert moved["reapplicable"] == true

      kept = current[second["id"]]["earlier_answer"]
      assert kept["changed_since"]["item_paths_changed"] == false
      assert kept["content_changed"] == false
    end

    test "QA 9: a move to a file only in the head's diff also reads unchanged paths", ctx do
      {[first, _second], _answers} = approved_at_h1!(ctx)
      [entry, other] = @left_open

      at_h2!(ctx, ["app/other.py"], [%{entry | "location" => "app/c.py:5-9"}, other],
        extra: ["app/c.py"]
      )

      moved = by_id(packet(ctx.sk_conn, ctx.slug, 1))[first["id"]]["earlier_answer"]
      assert moved["changed_since"]["item_paths"] == ["app/c.py"]
      assert moved["changed_since"]["item_paths_changed"] == false
      assert moved["content_changed"] == true
    end

    test "QA 9: a move to a file among H1's commit files reads unchanged paths", ctx do
      {[first, _second], _answers} = approved_at_h1!(ctx)
      [entry, other] = @left_open

      h1_commit = %{
        "sha" => sha(1),
        "parents" => [sha(0)],
        "changed_files" => @h1_files ++ [file("app/c.py")]
      }

      at_h2!(ctx, ["app/other.py"], [%{entry | "location" => "app/c.py:5"}, other],
        before: [h1_commit]
      )

      moved = by_id(packet(ctx.sk_conn, ctx.slug, 1))[first["id"]]["earlier_answer"]
      assert moved["changed_since"]["item_paths"] == ["app/c.py"]
      assert moved["changed_since"]["item_paths_changed"] == false
      assert moved["content_changed"] == true
    end

    test "content_changed is null when the earlier answer has no recorded content", ctx do
      {[first, _second], _answers} = approved_at_h1!(ctx)
      Repo.update_all(Answer, set: [content_digest: nil])
      at_h2!(ctx, ["app/other.py"])

      earlier = by_id(packet(ctx.sk_conn, ctx.slug, 1))[first["id"]]["earlier_answer"]
      assert earlier["content_changed"] == nil
      assert earlier["reapplicable"] == true
    end
  end

  describe "scenario 8: after a rebase changed_since is null" do
    test "H2's commits do not include H1", ctx do
      {[first, _second], _answers} = approved_at_h1!(ctx)

      doc =
        next_facts(sha(2), sha(0x21), ["app/other.py"],
          before: [%{"sha" => sha(0x21), "parents" => [sha(0)], "changed_files" => @h1_files}]
        )

      report!(ctx, doc)
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())

      earlier = by_id(packet(ctx.sk_conn, ctx.slug, 1))[first["id"]]["earlier_answer"]
      assert earlier["changed_since"] == nil
      assert earlier["content_changed"] == false
      assert earlier["reapplicable"] == true
    end
  end

  describe "scenario 3: re-apply two approvals through the API" do
    test "201 with both answers in posted order, naming T's answers, and 2 of 2 cleared",
         ctx do
      {[first, second], [first_answer, second_answer]} = approved_at_h1!(ctx)
      at_h2!(ctx, ["app/other.py"])

      data =
        ctx.sk_conn
        |> reapply(ctx.slug, %{"head" => sha(2), "item_ids" => [second["id"], first["id"]]})
        |> json_response(201)
        |> Map.fetch!("data")

      assert Enum.map(data, & &1["item_id"]) == [second["id"], first["id"]]

      owner_user_id =
        Repo.get!(GoodFlows.Accounts.AccountUser, ctx.sk_key.account_user_id).user_id

      for {stored, original} <- Enum.zip(data, [second_answer, first_answer]) do
        assert stored["answer"] == "approve"
        assert stored["head"] == sha(2)
        assert stored["channel"] == "cli"
        assert stored["note"] == original["note"]
        assert stored["carried_from"] == nil
        assert stored["answered_by"] == %{"user_id" => owner_user_id, "key_id" => ctx.sk_key.id}

        assert stored["reapplied_from"] == %{
                 "answer_id" => original["id"],
                 "head" => sha(1),
                 "answered_by" => original["answered_by"],
                 "answered_at" => original["inserted_at"]
               }
      end

      verdict = verdict(ctx.sk_conn, ctx.slug, 1)
      assert verdict["review"]["cleared"] == 2
      assert verdict["state"] == "mergeable"

      current = by_id(packet(ctx.sk_conn, ctx.slug, 1))
      assert current[first["id"]]["answer"]["reapplied_from"]["head"] == sha(1)
      assert current[first["id"]]["earlier_answer"]["reapplicable"] == false

      assert current[first["id"]]["earlier_answer"]["not_reapplicable_reason"] ==
               "answered_at_head"
    end

    test "a retry after a stored re-apply reads as answered_at_head", ctx do
      {[first, _second], _answers} = approved_at_h1!(ctx)
      at_h2!(ctx, ["app/other.py"])
      body = %{"head" => sha(2), "item_ids" => [first["id"]]}
      _ = ctx.sk_conn |> reapply(ctx.slug, body) |> json_response(201)

      errors =
        ctx.sk_conn |> reapply(ctx.slug, body) |> json_response(422) |> Map.fetch!("errors")

      assert [message] = errors["item_ids[0]"]
      assert message =~ "answered_at_head"
      assert answers_at(sha(2)) == 1
    end

    test "the feed has one answer_recorded event per answer at H2 with reapplied_from_head H1",
         ctx do
      {[first, second], _answers} = approved_at_h1!(ctx)
      at_h2!(ctx, ["app/other.py"])
      cursor = events(ctx.sk_conn, ctx.slug)["next_cursor"]

      _ =
        ctx.sk_conn
        |> reapply(ctx.slug, %{"head" => sha(2), "item_ids" => [second["id"], first["id"]]})
        |> json_response(201)

      recorded =
        events(ctx.sk_conn, ctx.slug, %{"after" => cursor})["data"]
        |> Enum.filter(&(&1["type"] == "answer_recorded"))

      assert Enum.map(recorded, & &1["data"]["item_id"]) == [second["id"], first["id"]]

      for event <- recorded do
        assert %{
                 "head" => head,
                 "answer" => "approve",
                 "carried_from_head" => nil,
                 "reapplied_from_head" => from
               } = event["data"]

        assert {head, from} == {sha(2), sha(1)}
        assert event["actor"]["key_id"] == ctx.sk_key.id
      end
    end

    test "answers given directly record reapplied_from_head null", ctx do
      {[first, _second], _answers} = approved_at_h1!(ctx)

      [event] =
        events(ctx.sk_conn, ctx.slug)["data"]
        |> Enum.filter(
          &(&1["type"] == "answer_recorded" and &1["data"]["item_id"] == first["id"])
        )

      assert Map.has_key?(event["data"], "reapplied_from_head")
      assert event["data"]["reapplied_from_head"] == nil
    end

    test "answers given directly have reapplied_from null", ctx do
      {_items, [first_answer, _second_answer]} = approved_at_h1!(ctx)
      assert Map.has_key?(first_answer, "reapplied_from")
      assert first_answer["reapplied_from"] == nil
    end
  end

  describe "spec scenario: re-applying a carried answer" do
    test "reapplied_from names H2, T and the time T approved", ctx do
      {[first, _second], [first_answer, _]} = approved_at_h1!(ctx)

      carried = next_facts(sha(2), sha(1), [], patch_id: @p)
      report!(ctx, carried)
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())

      carried_answer = by_id(packet(ctx.sk_conn, ctx.slug, 1))[first["id"]]["answer"]
      assert carried_answer["channel"] == "carried"

      doc =
        next_facts(sha(3), sha(2), ["app/other.py"],
          patch_id: @r,
          before: carried["commits"]
        )

      report!(ctx, doc)
      claims!(ctx.sk_conn, ctx.slug, 1, sha(3), open_claims())

      [stored] =
        ctx.sk_conn
        |> reapply(ctx.slug, %{"head" => sha(3), "item_ids" => [first["id"]]})
        |> json_response(201)
        |> Map.fetch!("data")

      assert stored["answered_by"]["key_id"] == ctx.sk_key.id

      assert stored["reapplied_from"] == %{
               "answer_id" => carried_answer["id"],
               "head" => sha(2),
               "answered_by" => first_answer["answered_by"],
               "answered_at" => first_answer["inserted_at"]
             }

      [event] =
        events(ctx.sk_conn, ctx.slug)["data"]
        |> Enum.filter(&(&1["type"] == "answer_recorded" and &1["data"]["head"] == sha(3)))

      assert event["data"]["reapplied_from_head"] == sha(2)
      assert event["data"]["carried_from_head"] == nil
    end

    test "a re-applied answer carries on the next identical push, and a later answer replaces it",
         ctx do
      {[first, _second], _answers} = approved_at_h1!(ctx)
      h2 = next_facts(sha(2), sha(1), ["app/other.py"])
      report!(ctx, h2)
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())

      [stored] =
        ctx.sk_conn
        |> reapply(ctx.slug, %{"head" => sha(2), "item_ids" => [first["id"]]})
        |> json_response(201)
        |> Map.fetch!("data")

      report!(ctx, next_facts(sha(3), sha(2), [], patch_id: @q, before: h2["commits"]))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(3), open_claims())

      carried = by_id(packet(ctx.sk_conn, ctx.slug, 1))[first["id"]]["answer"]
      assert carried["channel"] == "carried"
      assert carried["carried_from"]["answer_id"] == stored["id"]
      assert carried["reapplied_from"] == nil

      _ =
        ctx.sk_conn
        |> answer(ctx.slug, 1, first["id"], %{
          "head" => sha(3),
          "answer" => "request_change",
          "note" => "no"
        })
        |> json_response(201)

      assert by_id(packet(ctx.sk_conn, ctx.slug, 1))[first["id"]]["answer"]["answer"] ==
               "request_change"
    end
  end

  describe "scenario 4: one bad id stores nothing" do
    test "the second item's request_change is not re-applicable; 422 on item_ids[1]", ctx do
      {[first, second], _answers} = approved_at_h1!(ctx, [:approve, :request_change])
      at_h2!(ctx, ["app/other.py"])

      current = by_id(packet(ctx.sk_conn, ctx.slug, 1))
      assert current[second["id"]]["earlier_answer"]["reapplicable"] == false
      assert current[second["id"]]["earlier_answer"]["not_reapplicable_reason"] == "answer"
      assert current[first["id"]]["earlier_answer"]["reapplicable"] == true

      errors =
        ctx.sk_conn
        |> reapply(ctx.slug, %{"head" => sha(2), "item_ids" => [first["id"], second["id"]]})
        |> json_response(422)
        |> Map.fetch!("errors")

      assert Map.keys(errors) == ["item_ids[1]"]
      assert [message] = errors["item_ids[1]"]
      assert message =~ "answer"

      assert answers_at(sha(2)) == 0
      assert Enum.all?(packet(ctx.sk_conn, ctx.slug, 1)["items"], &(&1["answer"] == nil))
    end

    test "an id that is not an item at the head is 422 on its index", ctx do
      {[first, _second], _answers} = approved_at_h1!(ctx)
      at_h2!(ctx, ["app/other.py"])

      errors =
        ctx.sk_conn
        |> reapply(ctx.slug, %{"head" => sha(2), "item_ids" => ["open_items:nope", first["id"]]})
        |> json_response(422)
        |> Map.fetch!("errors")

      assert [message] = errors["item_ids[0]"]
      assert message =~ "not an item"
      assert answers_at(sha(2)) == 0
    end

    test "an item with no earlier answer is not re-applicable", ctx do
      facts!(ctx.sk_conn, ctx.slug, 1, sha(1), files: @h1_files, patch_id: @p)
      claims!(ctx.sk_conn, ctx.slug, 1, sha(1), open_claims())
      [item | _] = packet(ctx.sk_conn, ctx.slug, 1)["items"]

      errors =
        ctx.sk_conn
        |> reapply(ctx.slug, %{"head" => sha(1), "item_ids" => [item["id"]]})
        |> json_response(422)
        |> Map.fetch!("errors")

      assert [message] = errors["item_ids[0]"]
      assert message =~ "no earlier answer"
    end

    test "an answer whose member left and whose key is gone re-applies with null user_id and key_id",
         ctx do
      {[first, _second], [first_answer, _]} = approved_at_h1!(ctx)

      from(a in Answer, where: a.id == ^first_answer["id"])
      |> Repo.update_all(set: [account_user_id: nil, api_key_id: nil])

      at_h2!(ctx, ["app/other.py"])

      assert by_id(packet(ctx.sk_conn, ctx.slug, 1))[first["id"]]["earlier_answer"][
               "reapplicable"
             ]

      [stored] =
        ctx.sk_conn
        |> reapply(ctx.slug, %{"head" => sha(2), "item_ids" => [first["id"]]})
        |> json_response(201)
        |> Map.fetch!("data")

      assert stored["reapplied_from"] == %{
               "answer_id" => first_answer["id"],
               "head" => sha(1),
               "answered_by" => %{"user_id" => nil, "key_id" => nil},
               "answered_at" => first_answer["inserted_at"]
             }
    end
  end

  describe "which earlier answers are re-applicable" do
    test "a choose whose option is gone is option_removed", ctx do
      question = fn options ->
        %{
          "cr" => 1,
          "questions" => [
            %{"id" => "q1", "text" => "Keep?", "options" => options, "recommendation" => "keep"}
          ]
        }
      end

      facts!(ctx.sk_conn, ctx.slug, 1, sha(1), files: @h1_files, patch_id: @p)
      claims!(ctx.sk_conn, ctx.slug, 1, sha(1), question.(["keep", "drop"]))
      item = item!(packet(ctx.sk_conn, ctx.slug, 1), "question")

      _ =
        ctx.member_sk_conn
        |> answer(ctx.slug, 1, item["id"], %{
          "head" => sha(1),
          "answer" => "choose",
          "option" => "drop"
        })
        |> json_response(201)

      report!(ctx, next_facts(sha(2), sha(1), ["app/other.py"]))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), question.(["keep", "split"]))

      earlier = by_id(packet(ctx.sk_conn, ctx.slug, 1))[item["id"]]["earlier_answer"]
      assert earlier["reapplicable"] == false
      assert earlier["not_reapplicable_reason"] == "option_removed"

      errors =
        ctx.sk_conn
        |> reapply(ctx.slug, %{"head" => sha(2), "item_ids" => [item["id"]]})
        |> json_response(422)
        |> Map.fetch!("errors")

      assert [message] = errors["item_ids[0]"]
      assert message =~ "option_removed"
    end

    test "a choose re-applies with its option and note", ctx do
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

      facts!(ctx.sk_conn, ctx.slug, 1, sha(1), files: @h1_files, patch_id: @p)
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

      report!(ctx, next_facts(sha(2), sha(1), ["app/other.py"]))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), claims)

      assert [%{"answer" => "choose", "option" => "drop", "note" => "smaller"}] =
               ctx.sk_conn
               |> reapply(ctx.slug, %{"head" => sha(2), "item_ids" => [item["id"]]})
               |> json_response(201)
               |> Map.fetch!("data")
    end

    test "a diff_only_set approval is kind", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{"scenarios" => %{"require_approved_intent" => true}})

      facts!(ctx.sk_conn, ctx.slug, 1, sha(1), files: @h1_files, patch_id: @p)
      claims!(ctx.sk_conn, ctx.slug, 1, sha(1), %{"cr" => 1})

      _ =
        ctx.sk_conn
        |> post_json(cr_path(ctx.slug, 1, "/scenario-sets"), set_body(diff_fm(sha(9))))
        |> json_response(201)

      item = item!(packet(ctx.sk_conn, ctx.slug, 1), "diff_only_set")

      _ =
        ctx.member_sk_conn
        |> answer(ctx.slug, 1, item["id"], %{"head" => sha(1), "answer" => "approve"})
        |> json_response(201)

      report!(ctx, next_facts(sha(2), sha(1), ["app/other.py"]))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), %{"cr" => 1})

      earlier = by_id(packet(ctx.sk_conn, ctx.slug, 1))[item["id"]]["earlier_answer"]
      assert earlier["reapplicable"] == false
      assert earlier["not_reapplicable_reason"] == "kind"
    end

    test "a rejected scenario_set_approval is kind, checked before answer", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{"scenarios" => %{"require_approved_intent" => true}})
      Repo.update_all(ChangeRequest, set: [change_id: "add-export"])

      facts!(ctx.sk_conn, ctx.slug, 1, sha(1), files: @h1_files, patch_id: @p)
      claims!(ctx.sk_conn, ctx.slug, 1, sha(1), %{"cr" => 1})

      _ =
        ctx.sk_conn
        |> post_json(cr_path(ctx.slug, 1, "/scenario-sets"), set_body(intent_fm("add-export")))
        |> json_response(201)

      item = item!(packet(ctx.sk_conn, ctx.slug, 1), "scenario_set_approval")

      _ =
        ctx.member_sk_conn
        |> answer(ctx.slug, 1, item["id"], %{
          "head" => sha(1),
          "answer" => "reject",
          "note" => "S2 tests the wrong path"
        })
        |> json_response(201)

      report!(ctx, next_facts(sha(2), sha(1), ["app/other.py"]))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), %{"cr" => 1})

      earlier = by_id(packet(ctx.sk_conn, ctx.slug, 1))[item["id"]]["earlier_answer"]
      assert earlier["answer"]["answer"] == "reject"
      assert earlier["reapplicable"] == false
      assert earlier["not_reapplicable_reason"] == "kind"

      errors =
        ctx.sk_conn
        |> reapply(ctx.slug, %{"head" => sha(2), "item_ids" => [item["id"]]})
        |> json_response(422)
        |> Map.fetch!("errors")

      assert [message] = errors["item_ids[0]"]
      assert message =~ "(kind)"
      assert answers_at(sha(2)) == 0
    end
  end

  describe "scenario 7: a carried item offers no re-apply" do
    test "both items read answered_at_head", ctx do
      {_items, _answers} = approved_at_h1!(ctx)
      at_h2!(ctx, [], @left_open, patch_id: @p)

      for item <- packet(ctx.sk_conn, ctx.slug, 1)["items"] do
        assert item["answer"]["channel"] == "carried"
        assert item["earlier_answer"]["reapplicable"] == false
        assert item["earlier_answer"]["not_reapplicable_reason"] == "answered_at_head"
      end
    end
  end

  describe "scenario 10 and spec scenario: withdrawn at the head" do
    test "a withdrawn carried approval is answered_at_head", ctx do
      {[first, _second], _answers} = approved_at_h1!(ctx)
      at_h2!(ctx, [], @left_open, patch_id: @p)

      assert {:ok, _} =
               Review.withdraw(Repo.one!(ChangeRequest), member_actor(ctx), first["id"], sha(2))

      item = by_id(packet(ctx.sk_conn, ctx.slug, 1))[first["id"]]
      assert item["answer"] == nil
      assert item["earlier_answer"]["answer"]["head"] == sha(1)
      assert item["earlier_answer"]["reapplicable"] == false
      assert item["earlier_answer"]["not_reapplicable_reason"] == "answered_at_head"
    end

    test "a withdrawn re-apply shows T's approval, is not re-applicable, and can be approved",
         ctx do
      {[first, _second], [first_answer, _]} = approved_at_h1!(ctx)
      at_h2!(ctx, ["app/other.py"])

      _ =
        ctx.sk_conn
        |> reapply(ctx.slug, %{"head" => sha(2), "item_ids" => [first["id"]]})
        |> json_response(201)

      assert {:ok, _} =
               Review.withdraw(Repo.one!(ChangeRequest), member_actor(ctx), first["id"], sha(2))

      item = by_id(packet(ctx.sk_conn, ctx.slug, 1))[first["id"]]
      assert item["answer"] == nil
      assert item["earlier_answer"]["answer"]["id"] == first_answer["id"]
      assert item["earlier_answer"]["not_reapplicable_reason"] == "answered_at_head"

      _ =
        ctx.sk_conn
        |> reapply(ctx.slug, %{"head" => sha(2), "item_ids" => [first["id"]]})
        |> json_response(422)

      _ =
        ctx.sk_conn
        |> answer(ctx.slug, 1, first["id"], %{"head" => sha(2), "answer" => "approve"})
        |> json_response(201)
    end
  end

  describe "scenario 6: re-apply after the head moved stores nothing" do
    test "409 with the current head in errors.head", ctx do
      {[first, second], _answers} = approved_at_h1!(ctx)
      h2 = next_facts(sha(2), sha(1), ["app/other.py"])
      report!(ctx, h2)
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), open_claims())

      report!(
        ctx,
        next_facts(sha(3), sha(2), ["app/other.py"], patch_id: @r, before: h2["commits"])
      )

      body =
        ctx.sk_conn
        |> reapply(ctx.slug, %{"head" => sha(2), "item_ids" => [first["id"], second["id"]]})
        |> json_response(409)

      assert body["errors"]["head"] == sha(3)
      assert answers_at(sha(2)) == 0
      assert answers_at(sha(3)) == 0
    end

    test "the head check comes after body validation and before the item ids", ctx do
      {_items, _answers} = approved_at_h1!(ctx)
      at_h2!(ctx, ["app/other.py"])

      assert ctx.sk_conn
             |> reapply(ctx.slug, %{"head" => sha(1), "item_ids" => ["not-an-item"]})
             |> json_response(409)
             |> get_in(["errors", "head"]) == sha(2)

      errors =
        ctx.sk_conn
        |> reapply(ctx.slug, %{"head" => sha(1), "item_ids" => []})
        |> json_response(422)
        |> Map.fetch!("errors")

      assert Map.has_key?(errors, "item_ids")
    end
  end

  describe "the reapply body and route rules" do
    test "invalid bodies are 422 and store nothing", ctx do
      {[first, _second], _answers} = approved_at_h1!(ctx)
      at_h2!(ctx, ["app/other.py"])
      ids = Enum.map(1..201, &"open_items:#{&1}")

      for {body, key} <- [
            {%{"head" => sha(2), "item_ids" => [first["id"]], "note" => "x"}, "body"},
            {%{"item_ids" => [first["id"]]}, "head"},
            {%{"head" => nil, "item_ids" => [first["id"]]}, "head"},
            {%{"head" => "abc", "item_ids" => [first["id"]]}, "head"},
            {%{"head" => sha(2)}, "item_ids"},
            {%{"head" => sha(2), "item_ids" => []}, "item_ids"},
            {%{"head" => sha(2), "item_ids" => ids}, "item_ids"},
            {%{"head" => sha(2), "item_ids" => [first["id"], first["id"]]}, "item_ids[1]"},
            {%{"head" => sha(2), "item_ids" => [1]}, "item_ids[0]"},
            {[], "body"}
          ] do
        errors = ctx.sk_conn |> reapply(ctx.slug, body) |> json_response(422) |> Map.get("errors")
        assert Map.has_key?(errors, key), "#{inspect(body)}: #{inspect(errors)}"
      end

      assert answers_at(sha(2)) == 0
    end

    test "200 ids are accepted by the body check", ctx do
      {_items, _answers} = approved_at_h1!(ctx)
      at_h2!(ctx, ["app/other.py"])
      ids = Enum.map(1..200, &"open_items:#{&1}")

      errors =
        ctx.sk_conn
        |> reapply(ctx.slug, %{"head" => sha(2), "item_ids" => ids})
        |> json_response(422)
        |> Map.fetch!("errors")

      refute Map.has_key?(errors, "item_ids")
      assert Map.has_key?(errors, "item_ids[0]")
    end

    test "an over-long id is not an item at the head", ctx do
      {[first, _second], _answers} = approved_at_h1!(ctx)
      at_h2!(ctx, ["app/other.py"])
      long = "open_items:" <> String.duplicate("x", 2_000)

      errors =
        ctx.sk_conn
        |> reapply(ctx.slug, %{"head" => sha(2), "item_ids" => [first["id"], long]})
        |> json_response(422)
        |> Map.fetch!("errors")

      assert Map.keys(errors) == ["item_ids[1]"]
      assert [message] = errors["item_ids[1]"]
      assert message =~ "not an item at the head"
      assert answers_at(sha(2)) == 0
    end

    test "a closed change request is 409 without errors.head, before body validation", ctx do
      {[first, _second], _answers} = approved_at_h1!(ctx)
      at_h2!(ctx, ["app/other.py"])

      _ =
        ctx.sk_conn
        |> post_json(cr_path(ctx.slug, 1, "/close"), %{})
        |> json_response(200)

      for body <- [
            %{"head" => sha(2), "item_ids" => [first["id"]]},
            %{"bogus" => true},
            %{"head" => sha(1), "item_ids" => [first["id"]]}
          ] do
        errors = ctx.sk_conn |> reapply(ctx.slug, body) |> json_response(409) |> Map.get("errors")
        refute Map.has_key?(errors, "head")
      end

      assert answers_at(sha(2)) == 0
    end

    test "public keys are 403, other accounts and unknown numbers 404", ctx do
      {[first, _second], _answers} = approved_at_h1!(ctx)
      at_h2!(ctx, ["app/other.py"])
      body = %{"head" => sha(2), "item_ids" => [first["id"]]}

      assert ctx.pk_conn |> reapply(ctx.slug, body) |> json_response(403)
      assert ctx.other_conn |> reapply(ctx.slug, body) |> json_response(404)

      assert ctx.sk_conn
             |> post_json(cr_path(ctx.slug, 9, "/review/reapply"), body)
             |> json_response(404)

      assert build_conn()
             |> post_json(cr_path(ctx.slug, 1, "/review/reapply"), body)
             |> json_response(401)

      assert answers_at(sha(2)) == 0
    end
  end

  describe "sensitive path items keyed on file blobs" do
    @glob "app/priv/repo/migrations/**"
    @mig_a "app/priv/repo/migrations/20261201_a.exs"
    @mig_b "app/priv/repo/migrations/20261202_a.exs"
    @blob_x String.duplicate("d4", 20)
    @blob_y String.duplicate("e5", 20)

    defp migration_policy!(ctx),
      do:
        policy!(ctx.sk_conn, ctx.slug, %{
          "paths" => [%{"glob" => @glob, "outcome" => "needs_review"}]
        })

    defp migration_claims(path),
      do: %{
        "cr" => 1,
        "decisions" => [%{"id" => "d1", "path" => path, "hunk" => "@@ -0,0 +1 @@", "note" => "n"}]
      }

    defp migration_approved_at_h1!(ctx, status \\ "added") do
      migration_policy!(ctx)
      added = file(@mig_a, status: status, additions: 5, blob: @blob_x)
      facts!(ctx.sk_conn, ctx.slug, 1, sha(1), files: [added], patch_id: @p)
      claims!(ctx.sk_conn, ctx.slug, 1, sha(1), migration_claims(@mig_a))
      item = item!(packet(ctx.sk_conn, ctx.slug, 1), "sensitive_path")

      _ =
        ctx.member_sk_conn
        |> answer(ctx.slug, 1, item["id"], %{"head" => sha(1), "answer" => "approve"})
        |> json_response(201)

      assert verdict(ctx.sk_conn, ctx.slug, 1)["review"]["cleared"] == 1
      {item, added}
    end

    defp migration_h2!(ctx, files, changed, path, patch_id \\ @q) do
      doc = git_facts(sha(2), files: files, patch_id: patch_id)

      doc = %{
        doc
        | "commits" => [
            %{"sha" => sha(1), "parents" => [sha(0)], "changed_files" => [hd(files)]},
            %{"sha" => sha(2), "parents" => [sha(1)], "changed_files" => changed}
          ]
      }

      report!(ctx, doc)
      claims!(ctx.sk_conn, ctx.slug, 1, sha(2), migration_claims(path))
      item!(packet(ctx.sk_conn, ctx.slug, 1), "sensitive_path")
    end

    test "QA 1: a renamed migration with the same blob keeps its item and answer", ctx do
      {at_h1, _added} = migration_approved_at_h1!(ctx)
      renamed = file(@mig_b, status: "added", additions: 5, blob: @blob_x)

      moved =
        file(@mig_b,
          status: "renamed",
          old_path: @mig_a,
          additions: 0,
          deletions: 0,
          blob: @blob_x
        )

      at_h2 = migration_h2!(ctx, [renamed], [moved], @mig_b)

      assert at_h2["id"] == at_h1["id"]
      assert at_h2["subject"] == [@glob, @mig_b]
      assert [%{"path" => @mig_b}] = at_h2["data"]["files"]
      refute Map.has_key?(hd(at_h2["data"]["files"]), "blob")

      assert %{
               "answer" => %{"answer" => "approve", "head" => head},
               "reapplicable" => true,
               "content_changed" => false
             } = at_h2["earlier_answer"]

      assert head == sha(1)
    end

    test "QA 2: an edited file gets a new item with no earlier answer", ctx do
      {at_h1, added} = migration_approved_at_h1!(ctx)
      edited = %{added | "blob" => @blob_y}
      at_h2 = migration_h2!(ctx, [edited], [%{edited | "status" => "modified"}], @mig_a)

      assert at_h2["id"] != at_h1["id"]
      assert at_h2["subject"] == [@glob, @mig_a]
      assert at_h2["earlier_answer"] == nil
    end

    test "QA 3: heads without blobs keep path ids", ctx do
      migration_policy!(ctx)
      added = file(@mig_a, status: "added", additions: 5)
      facts!(ctx.sk_conn, ctx.slug, 1, sha(1), files: [added], patch_id: @p)
      at_h1 = item!(packet(ctx.sk_conn, ctx.slug, 1), "sensitive_path")
      at_h2 = migration_h2!(ctx, [added], [%{added | "status" => "modified"}], @mig_a)

      assert at_h2["id"] == at_h1["id"]
    end

    test "a pure rename (modified, then renamed with the same blob) keeps the content", ctx do
      {at_h1, modified} = migration_approved_at_h1!(ctx, "modified")

      renamed =
        modified |> Map.merge(%{"path" => @mig_b, "status" => "renamed", "old_path" => @mig_a})

      at_h2 = migration_h2!(ctx, [renamed], [renamed], @mig_b)

      assert at_h2["id"] == at_h1["id"]

      assert %{"reapplicable" => true, "content_changed" => false} = at_h2["earlier_answer"]
    end

    test "a decision on one file's path and another's old_path takes the path file's blob",
         ctx do
      migration_policy!(ctx)
      kept = file(@mig_a, additions: 5, blob: @blob_x)
      copy = file(@mig_b, status: "copied", old_path: @mig_a, additions: 2, blob: @blob_y)
      facts!(ctx.sk_conn, ctx.slug, 1, sha(1), files: [kept, copy], patch_id: @p)
      claims!(ctx.sk_conn, ctx.slug, 1, sha(1), migration_claims(@mig_a))
      at_h1 = item!(packet(ctx.sk_conn, ctx.slug, 1), "sensitive_path")

      _ =
        ctx.member_sk_conn
        |> answer(ctx.slug, 1, at_h1["id"], %{"head" => sha(1), "answer" => "approve"})
        |> json_response(201)

      added = copy |> Map.delete("old_path") |> Map.put("status", "added")
      at_h2 = migration_h2!(ctx, [kept, added], [added], @mig_a)

      assert at_h2["id"] == at_h1["id"]
      assert at_h2["earlier_answer"]["content_changed"] == false
    end

    test "withdrawing the answer to a blob-keyed item clears it", ctx do
      {item, _added} = migration_approved_at_h1!(ctx)

      assert {:ok, _} =
               Review.withdraw(Repo.one!(ChangeRequest), member_actor(ctx), item["id"], sha(1))

      assert verdict(ctx.sk_conn, ctx.slug, 1)["review"]["cleared"] == 0
    end

    test "the same blob with other line counts keeps the id and does not carry", ctx do
      {at_h1, added} = migration_approved_at_h1!(ctx)
      grown = %{added | "additions" => 6, "deletions" => 1}
      at_h2 = migration_h2!(ctx, [grown], [%{grown | "status" => "modified"}], @mig_a, @p)

      assert at_h2["id"] == at_h1["id"]
      assert at_h2["answer"] == nil
      assert at_h2["earlier_answer"]["content_changed"] == true
      assert verdict(ctx.sk_conn, ctx.slug, 1)["review"]["cleared"] == 0
    end

    test "an item without blobs keeps the id and content digest it had before blobs", ctx do
      migration_policy!(ctx)

      files = [
        file("app/priv/repo/migrations/2_b.exs", additions: 7, deletions: 2),
        file("app/priv/repo/migrations/1_c.exs",
          status: "renamed",
          old_path: "app/priv/repo/migrations/0_a.exs",
          additions: 3
        )
      ]

      facts!(ctx.sk_conn, ctx.slug, 1, sha(1), files: files, patch_id: @p)

      claims!(
        ctx.sk_conn,
        ctx.slug,
        1,
        sha(1),
        migration_claims("app/priv/repo/migrations/0_a.exs")
      )

      item = item!(packet(ctx.sk_conn, ctx.slug, 1), "sensitive_path")

      _ =
        ctx.member_sk_conn
        |> answer(ctx.slug, 1, item["id"], %{"head" => sha(1), "answer" => "approve"})
        |> json_response(201)

      digest =
        Repo.one!(from a in Answer, where: a.item_id == ^item["id"], select: a.content_digest)

      assert {item["id"], Base.encode16(digest, case: :lower)} ==
               {"path_match:ca2e2cb928b24c536696d5516a4838b9ea4d906b32e07768df41b7311e7ba40f",
                "326211e1281294f80965e987ae890bbbb0aadfc283a43883a8f4fd4900a84b94"}
    end
  end
end
