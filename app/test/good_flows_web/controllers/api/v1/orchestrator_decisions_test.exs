defmodule GoodFlowsWeb.Api.V1.OrchestratorDecisionsTest do
  @moduledoc """
  The orchestrator-decisions routes: builders' questions, their answers and
  the orchestrator's merge approval of a change request.
  """
  use GoodFlowsWeb.ConnCase, async: true

  import GoodFlows.AccountsFixtures
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.MergeFixtures
  import GoodFlows.ReviewFixtures
  import GoodFlows.SpryFixtures
  import OpenApiSpex.TestAssertions

  alias GoodFlows.Accounts
  alias GoodFlows.Caches.Keys
  alias GoodFlows.Repo
  alias GoodFlows.StoredChangeFixtures
  alias GoodFlowsWeb.ApiSpec

  # An em space and a no-break space: blank, but not to an ASCII-only trim.
  @blank "\u2003\u00A0"
  @too_long String.duplicate("é", 5_001)

  setup :api_setup

  # `sk_conn` is an owner's key, which writes policies. The orchestrator
  # (`bot`) and the builder are two plain members with a key each.
  setup ctx do
    {bot, bot_conn, bot_key} = member(ctx.account)
    {builder, builder_conn, builder_key} = member(ctx.account)
    project = project_fixture(ctx.account)

    %{
      project: project,
      slug: project.slug,
      bot: bot,
      bot_conn: bot_conn,
      bot_key: bot_key,
      builder: builder,
      builder_conn: builder_conn,
      builder_key: builder_key
    }
  end

  defp member(account) do
    account_user = account_user_fixture(account, user_fixture(), :member)
    {key, token} = api_key_fixture(account_user, %{type: :private})
    {account_user, api_conn(token), key}
  end

  defp orchestrate!(ctx, limits \\ %{}, previous \\ 0) do
    section = Map.put(limits, "user_id", ctx.bot.user_id)
    policy!(ctx.sk_conn, ctx.slug, %{"orchestrator" => section}, previous)
  end

  defp questions_path(slug, number), do: cr_path(slug, number, "/questions")
  defp answer_path(slug, number, id), do: cr_path(slug, number, "/questions/#{id}/answer")
  defp approval_path(slug, number), do: cr_path(slug, number, "/merge-approval")

  defp ask(conn, ctx, number, body), do: post_json(conn, questions_path(ctx.slug, number), body)

  defp ask!(ctx, number, body, status \\ 201) do
    body = ctx.builder_conn |> ask(ctx, number, body) |> json_response(status)
    assert_schema(body, "QuestionResponse", ApiSpec.spec())
    body["data"]
  end

  defp reply(conn, ctx, number, id, body),
    do: post_json(conn, answer_path(ctx.slug, number, id), body)

  defp reply!(conn, ctx, number, id, body, status \\ 201) do
    body = conn |> reply(ctx, number, id, body) |> json_response(status)
    assert_schema(body, "QuestionResponse", ApiSpec.spec())
    body["data"]
  end

  defp questions!(ctx, number) do
    body = ctx.builder_conn |> get(questions_path(ctx.slug, number)) |> json_response(200)
    assert_schema(body, "QuestionListResponse", ApiSpec.spec())
    body["data"]
  end

  defp approve(conn, ctx, number, body \\ %{}),
    do: post_json(conn, approval_path(ctx.slug, number), body)

  defp approve!(conn, ctx, number, body \\ %{}, status \\ 201) do
    body = conn |> approve(ctx, number, body) |> json_response(status)
    assert_schema(body, "MergeApprovalResponse", ApiSpec.spec())
    body["data"]
  end

  defp approval!(ctx, number) do
    body = ctx.builder_conn |> get(approval_path(ctx.slug, number)) |> json_response(200)
    assert_schema(body, "MergeApprovalResponse", ApiSpec.spec())
    body["data"]
  end

  defp refused(conn, status) do
    errors = json_response(conn, status)["errors"]
    assert errors["detail"] =~ ~r/\w/
    errors["error"]
  end

  # A draft change request linked to `id`, whose approved version has `door`.
  defp linked!(ctx, id, door) do
    StoredChangeFixtures.store_change!(ctx.project, ctx.sk_key, id,
      files: %{"change.md" => StoredChangeFixtures.change_md(id, "door: #{door}\n")},
      state: "ready_for_agent",
      approved: true
    )

    create_cr(ctx.builder_conn, ctx.slug, %{"change_id" => id})["number"]
  end

  describe "questions" do
    test "a builder asks once and reads the orchestrator's answer across heads", ctx do
      orchestrate!(ctx)
      number = create_cr(ctx.builder_conn, ctx.slug)["number"]
      assert questions!(ctx, number) == []

      body = %{"question" => "Keep v1?", "recommendation" => "Yes", "risk" => "ordinary"}
      asked = ask!(ctx, number, body)

      assert %{
               "question" => "Keep v1?",
               "recommendation" => "Yes",
               "risk" => "ordinary",
               "state" => "open",
               "answer" => nil
             } = asked

      assert asked["asked_by"] ==
               %{"user_id" => ctx.builder.user_id, "key_id" => ctx.builder_key.id}

      assert {:ok, _at, 0} = DateTime.from_iso8601(asked["inserted_at"])

      assert ask!(ctx, number, body, 200) == asked
      # The text alone makes it the same question.
      assert ask!(ctx, number, %{"question" => "Keep v1?", "risk" => "risky"}, 200) == asked
      assert questions!(ctx, number) == [asked]

      given = %{"answer" => "Yes, keep it", "note" => "Until June"}
      answered = reply!(ctx.bot_conn, ctx, number, asked["id"], given)

      assert %{"state" => "answered", "answer" => answer} = answered

      assert %{
               "answer" => "Yes, keep it",
               "note" => "Until June",
               "by_orchestrator" => true
             } = answer

      assert answer["answered_by"] ==
               %{"user_id" => ctx.bot.user_id, "key_id" => ctx.bot_key.id}

      assert {:ok, _at, 0} = DateTime.from_iso8601(answer["answered_at"])
      assert questions!(ctx, number) == [answered]

      assert reply!(ctx.bot_conn, ctx, number, asked["id"], given, 200) == answered

      for {conn, body} <- [
            {ctx.builder_conn, %{"answer" => "No"}},
            {ctx.builder_conn, given},
            {ctx.bot_conn, %{"answer" => "No", "note" => "Until June"}},
            {ctx.bot_conn, %{"answer" => "Yes, keep it"}}
          ] do
        assert conn |> reply(ctx, number, asked["id"], body) |> refused(409) ==
                 "already_answered"
      end

      # Asking it again relays the answer, and a new head changes nothing.
      assert ask!(ctx, number, body, 200) == answered
      facts!(ctx.builder_conn, ctx.slug, number, sha(1))
      facts!(ctx.builder_conn, ctx.slug, number, sha(2))
      assert questions!(ctx, number) == [answered]
    end

    test "a stored answer is returned whatever the limits say now", ctx do
      orchestrate!(ctx)
      number = create_cr(ctx.builder_conn, ctx.slug)["number"]
      %{"id" => id} = ask!(ctx, number, %{"question" => "A?", "risk" => "ordinary"})
      answered = reply!(ctx.bot_conn, ctx, number, id, %{"answer" => "Yes"})

      orchestrate!(ctx, %{"answer_questions" => "none"}, 1)
      again = %{"answer" => "Yes", "note" => nil}
      assert reply!(ctx.bot_conn, ctx, number, id, again, 200) == answered

      assert ctx.bot_conn |> reply(ctx, number, id, %{"answer" => "No"}) |> refused(409) ==
               "already_answered"

      # by_orchestrator says who the answerer was then, not who it is now.
      policy!(ctx.sk_conn, ctx.slug, %{}, 2)
      assert questions!(ctx, number) == [answered]
    end

    test "the orchestrator answers no risky or unlabeled question by default", ctx do
      orchestrate!(ctx)
      number = create_cr(ctx.builder_conn, ctx.slug)["number"]
      risky = ask!(ctx, number, %{"question" => "Drop it?", "risk" => "risky"})
      bare = ask!(ctx, number, %{"question" => "Which?"})
      null = ask!(ctx, number, %{"question" => "How?", "risk" => nil, "recommendation" => nil})

      assert Enum.map([risky, bare, null], & &1["risk"]) == ~w(risky risky risky)
      assert null["recommendation"] == nil

      for %{"id" => id} <- [risky, bare] do
        conn = reply(ctx.bot_conn, ctx, number, id, %{"answer" => "Yes"})
        assert json_response(conn, 403)["errors"]["detail"] =~ "orchestrator.answer_questions"
        assert refused(conn, 403) == "orchestrator_forbidden"
      end

      assert questions!(ctx, number) == [risky, bare, null]

      by_person = reply!(ctx.sk_conn, ctx, number, risky["id"], %{"answer" => "No"})
      assert by_person["answer"]["by_orchestrator"] == false

      orchestrate!(ctx, %{"answer_questions" => "any"}, 1)
      by_bot = reply!(ctx.bot_conn, ctx, number, bare["id"], %{"answer" => "The first"})
      assert by_bot["answer"]["by_orchestrator"] == true

      orchestrate!(ctx, %{"answer_questions" => "none"}, 2)
      ordinary = ask!(ctx, number, %{"question" => "Name?", "risk" => "ordinary"})

      assert ctx.bot_conn
             |> reply(ctx, number, ordinary["id"], %{"answer" => "x"})
             |> refused(403) ==
               "orchestrator_forbidden"
    end

    test "an orchestrator who became an admin answers nothing", ctx do
      any = Map.new(~w(approve_changes merge answer_questions answer_reviews), &{&1, "any"})
      orchestrate!(ctx, any)
      number = create_cr(ctx.builder_conn, ctx.slug)["number"]
      asked = ask!(ctx, number, %{"question" => "Which?", "risk" => "ordinary"})
      {:ok, _promoted} = Accounts.update_account_user_role(ctx.bot, :admin)

      assert ctx.bot_conn |> reply(ctx, number, asked["id"], %{"answer" => "x"}) |> refused(403) ==
               "orchestrator_forbidden"

      assert ctx.bot_conn |> approve(ctx, number) |> refused(403) == "orchestrator_forbidden"
      assert questions!(ctx, number) == [asked]
      assert approval!(ctx, number) == nil
    end

    test "the 201st question is refused, an existing one still returned", ctx do
      number = create_cr(ctx.builder_conn, ctx.slug)["number"]
      for n <- 1..200, do: ask!(ctx, number, %{"question" => "Question #{n}?"})

      conn = ask(ctx.builder_conn, ctx, number, %{"question" => "One more?"})
      assert_schema(json_response(conn, 409), "DecisionConflictResponse", ApiSpec.spec())
      assert refused(conn, 409) == "too_many_questions"
      assert ask!(ctx, number, %{"question" => "Question 7?"}, 200)["question"] == "Question 7?"

      assert Enum.map(questions!(ctx, number), & &1["question"]) ==
               for(n <- 1..200, do: "Question #{n}?")

      other = create_cr(ctx.builder_conn, ctx.slug)["number"]
      assert ask!(ctx, other, %{"question" => "One more?"})["state"] == "open"
    end

    test "bodies follow the strict rules, with an error on the key at fault", ctx do
      orchestrate!(ctx)
      number = create_cr(ctx.builder_conn, ctx.slug)["number"]
      longest = String.duplicate("é", 5_000)

      for {body, key} <- [
            {%{}, "question"},
            {%{"question" => nil}, "question"},
            {%{"question" => ""}, "question"},
            {%{"question" => " \n\t"}, "question"},
            {%{"question" => @blank}, "question"},
            {%{"question" => @too_long}, "question"},
            {%{"question" => 1}, "question"},
            {%{"question" => "a", "recommendation" => " "}, "recommendation"},
            {%{"question" => "a", "recommendation" => @blank}, "recommendation"},
            {%{"question" => "a", "recommendation" => @too_long}, "recommendation"},
            {%{"question" => "a", "risk" => "low"}, "risk"},
            {%{"question" => "a", "state" => "open"}, "body"},
            {[], "body"}
          ] do
        errors =
          ctx.builder_conn
          |> ask(ctx, number, body)
          |> json_response(422)
          |> Map.fetch!("errors")

        assert Map.keys(errors) == [key], inspect(Map.keys(errors))
      end

      assert questions!(ctx, number) == []

      %{"id" => id} =
        ask!(ctx, number, %{
          "question" => longest,
          "recommendation" => longest,
          "risk" => "ordinary"
        })

      for {body, key} <- [
            {%{}, "answer"},
            {%{"answer" => " "}, "answer"},
            {%{"answer" => @blank}, "answer"},
            {%{"answer" => @too_long}, "answer"},
            {%{"answer" => "a", "note" => ""}, "note"},
            {%{"answer" => "a", "note" => @blank}, "note"},
            {%{"answer" => "a", "note" => @too_long}, "note"},
            {%{"answer" => "a", "head" => nil}, "body"}
          ] do
        errors = ctx.bot_conn |> reply(ctx, number, id, body) |> json_response(422)
        assert Map.keys(errors["errors"]) == [key]
      end

      assert [%{"state" => "open"}] = questions!(ctx, number)

      for {body, key} <- [
            {%{"note" => " "}, "note"},
            {%{"note" => @blank}, "note"},
            {%{"note" => @too_long}, "note"},
            {%{"head" => sha(1)}, "body"},
            {[], "body"}
          ] do
        errors = ctx.bot_conn |> approve(ctx, number, body) |> json_response(422)
        assert Map.keys(errors["errors"]) == [key]
      end

      assert ctx.builder_conn |> ask(ctx, number, "{") |> json_response(400)
      duplicate = ~s({"question": "a", "question": "b"})
      assert ctx.builder_conn |> ask(ctx, number, duplicate) |> json_response(422)
    end
  end

  describe "merge approval" do
    test "the orchestrator approves a two-way change once, and nothing else changes", ctx do
      orchestrate!(ctx)
      number = linked!(ctx, "two-way", "two_way")
      facts!(ctx.builder_conn, ctx.slug, number, sha(1))
      before = verdict(ctx.builder_conn, ctx.slug, number)
      assert approval!(ctx, number) == nil

      stored = approve!(ctx.bot_conn, ctx, number, %{"note" => "Ship it"})
      assert stored["note"] == "Ship it"

      assert stored["approved_by"] ==
               %{"user_id" => ctx.bot.user_id, "key_id" => ctx.bot_key.id}

      assert {:ok, _at, 0} = DateTime.from_iso8601(stored["approved_at"])
      assert approve!(ctx.bot_conn, ctx, number, %{"note" => nil}, 200) == stored
      assert approval!(ctx, number) == stored
      assert verdict(ctx.builder_conn, ctx.slug, number) == before

      # It outlives a new head, a new policy, and closing and reopening.
      facts!(ctx.builder_conn, ctx.slug, number, sha(2))
      policy!(ctx.sk_conn, ctx.slug, %{}, 1)
      assert approval!(ctx, number) == stored

      for action <- ~w(close reopen) do
        ctx.builder_conn |> post(cr_path(ctx.slug, number, "/#{action}")) |> json_response(200)
        assert approval!(ctx, number) == stored
      end
    end

    test "only the orchestrator approves", ctx do
      number = linked!(ctx, "two-way", "two_way")

      # No project orchestrator: nobody may.
      for conn <- [ctx.bot_conn, ctx.sk_conn] do
        assert conn |> approve(ctx, number) |> refused(403) == "not_orchestrator"
      end

      orchestrate!(ctx)

      for conn <- [ctx.builder_conn, ctx.sk_conn] do
        assert conn |> approve(ctx, number) |> refused(403) == "not_orchestrator"
      end

      assert approval!(ctx, number) == nil
      approve!(ctx.bot_conn, ctx, number)
      assert ctx.builder_conn |> approve(ctx, number) |> refused(403) == "not_orchestrator"
    end

    test "a one-way or unlinked change request needs merge any", ctx do
      orchestrate!(ctx)
      one_way = linked!(ctx, "one-way", "one_way")
      unlinked = create_cr(ctx.builder_conn, ctx.slug)["number"]

      for number <- [one_way, unlinked] do
        conn = approve(ctx.bot_conn, ctx, number)
        assert json_response(conn, 403)["errors"]["detail"] =~ "orchestrator.merge"
        assert refused(conn, 403) == "orchestrator_forbidden"
        assert approval!(ctx, number) == nil
      end

      orchestrate!(ctx, %{"merge" => "any"}, 1)
      stored = approve!(ctx.bot_conn, ctx, one_way)
      approve!(ctx.bot_conn, ctx, unlinked)

      orchestrate!(ctx, %{"merge" => "none"}, 2)
      assert approve!(ctx.bot_conn, ctx, one_way, %{}, 200) == stored

      two_way = linked!(ctx, "two-way", "two_way")
      assert ctx.bot_conn |> approve(ctx, two_way) |> refused(403) == "orchestrator_forbidden"
    end

    test "the approved version's door decides, not the latest version's", ctx do
      orchestrate!(ctx)
      id = "changed-door"
      number = linked!(ctx, id, "one_way")

      # An archive push stores version 2 without changing what was approved.
      {1, _} =
        Repo.insert_all(GoodFlows.StoredChanges.Version, [
          %{
            id: Ecto.UUID.generate(),
            stored_change_id: Repo.get_by!(GoodFlows.StoredChanges.Change, change_id: id).id,
            version: 2,
            archived: true,
            size: "small",
            door: "two_way",
            capabilities: [],
            depends_on: [],
            files: %{},
            digest: <<0>>,
            dirty: false,
            inserted_at: DateTime.utc_now()
          }
        ])

      Repo.get_by!(GoodFlows.StoredChanges.Change, change_id: id)
      |> Ecto.Changeset.change(latest_version: 2, door: "two_way")
      |> Repo.update!()

      assert ctx.bot_conn |> approve(ctx, number) |> refused(403) == "orchestrator_forbidden"
    end

    test "no lease or merge report needs an approval", ctx do
      orchestrate!(ctx)
      number = mergeable!(ctx.builder_conn, ctx.slug, sha(1))
      lease = acquire!(ctx.builder_conn, ctx.slug, number, sha(1), sha(0))

      report =
        ctx.builder_conn
        |> merged(ctx.slug, number, sha(9), %{"lease_id" => lease["id"]})
        |> json_response(200)

      assert report["data"]["state"] == "merged"
      assert approval!(ctx, number) == nil
    end
  end

  test "questions, answers and merge approvals outlive the members who wrote them", ctx do
    orchestrate!(ctx, %{"merge" => "any"})
    number = create_cr(ctx.builder_conn, ctx.slug)["number"]
    body = %{"question" => "Keep v1?", "recommendation" => "Yes", "risk" => "ordinary"}
    %{"id" => id} = ask!(ctx, number, body)
    given = %{"answer" => "Keep it", "note" => "Until June"}
    answered = reply!(ctx.bot_conn, ctx, number, id, given)
    approved = approve!(ctx.bot_conn, ctx, number, %{"note" => "Ship it"})

    for member <- [ctx.builder, ctx.bot] do
      user = Repo.preload(member, :user).user
      assert {:ok, _removed} = Accounts.remove_user_from_account(ctx.account, user)
    end

    # The members' keys went with them, so the owner's key reads.
    reader = %{ctx | builder_conn: ctx.sk_conn}
    gone = %{"user_id" => nil, "key_id" => nil}

    assert questions!(reader, number) == [
             %{
               answered
               | "asked_by" => gone,
                 "answer" => %{answered["answer"] | "answered_by" => gone}
             }
           ]

    assert answered["answer"]["by_orchestrator"] == true
    assert approval!(reader, number) == %{approved | "approved_by" => gone}
  end

  describe "access" do
    test "only the account's private keys, for things that exist", ctx do
      orchestrate!(ctx, %{"merge" => "any", "answer_questions" => "any"})
      number = create_cr(ctx.builder_conn, ctx.slug)["number"]
      secret = "Which secret plan?"
      %{"id" => id} = ask!(ctx, number, %{"question" => secret})
      other = create_cr(ctx.builder_conn, ctx.slug)["number"]

      owner = Repo.preload(ctx.sk_key, :account_user).account_user
      {:ok, {_key, ck}} = Keys.mint(owner, ctx.project, %{"access" => "read_write"})

      calls = fn conn, slug, number, id ->
        [
          get(conn, questions_path(slug, number)),
          post_json(conn, questions_path(slug, number), %{"question" => "New?"}),
          post_json(conn, answer_path(slug, number, id), %{"answer" => "x"}),
          get(conn, approval_path(slug, number)),
          post_json(conn, approval_path(slug, number), %{})
        ]
      end

      for {conn, status} <- [
            {ctx.pk_conn, 403},
            {api_conn(ck), 403},
            {build_conn(), 401},
            {api_conn("sk_unknown"), 401},
            {ctx.other_conn, 404}
          ],
          response <- calls.(conn, ctx.slug, number, id) do
        assert response.status == status
        refute response.resp_body =~ secret
      end

      for response <- calls.(ctx.bot_conn, ctx.slug, 999, id), do: assert(response.status == 404)

      for response <- calls.(ctx.bot_conn, "no-such", number, id),
          do: assert(response.status == 404)

      for {number, id} <- [{number, Ecto.UUID.generate()}, {number, "nope"}, {other, id}] do
        assert ctx.bot_conn |> reply(ctx, number, id, %{"answer" => "x"}) |> json_response(404)
      end

      assert [%{"state" => "open"}] = questions!(ctx, number)
      assert approval!(ctx, number) == nil
    end

    test "a closed or merged change request takes no write and stays readable", ctx do
      orchestrate!(ctx, %{"answer_questions" => "none"})
      closed = create_cr(ctx.builder_conn, ctx.slug)["number"]
      merged = mergeable!(ctx.builder_conn, ctx.slug, sha(1))
      asked = Map.new([closed, merged], &{&1, ask!(ctx, &1, %{"question" => "Open?"})})

      ctx.builder_conn |> post(cr_path(ctx.slug, closed, "/close")) |> json_response(200)
      ctx.builder_conn |> merged(ctx.slug, merged, sha(9)) |> json_response(200)

      for {number, state} <- [{closed, "closed"}, {merged, "merged"}] do
        id = asked[number]["id"]

        # Refused before the body or the orchestrator's limits are looked at.
        for conn <- [
              ask(ctx.builder_conn, ctx, number, %{"question" => "New?"}),
              ask(ctx.builder_conn, ctx, number, %{"unknown" => 1}),
              ask(ctx.builder_conn, ctx, number, %{"question" => "Open?"}),
              reply(ctx.sk_conn, ctx, number, id, %{"answer" => "x"}),
              reply(ctx.bot_conn, ctx, number, id, %{"answer" => "x"}),
              reply(ctx.bot_conn, ctx, number, id, "{"),
              approve(ctx.bot_conn, ctx, number),
              approve(ctx.builder_conn, ctx, number)
            ] do
          assert json_response(conn, 409)["errors"]["detail"] =~ state
        end

        assert questions!(ctx, number) == [asked[number]]
        assert approval!(ctx, number) == nil
      end

      ctx.builder_conn |> post(cr_path(ctx.slug, closed, "/reopen")) |> json_response(200)
      assert questions!(ctx, closed) == [asked[closed]]
      assert reply!(ctx.sk_conn, ctx, closed, asked[closed]["id"], %{"answer" => "x"})
    end

    test "the OpenAPI document describes the routes", ctx do
      doc = ctx.conn |> get(~p"/api/v1/openapi") |> json_response(200)
      base = "/api/v1/projects/{project}/change-requests/{number}"
      write = ~w(200 201 400 401 403 404 406 408 409 413 415 422)

      for {path, verb, codes} <- [
            {"/questions", "get", ~w(200 401 403 404 406 422)},
            {"/questions", "post", write},
            {"/questions/{question_id}/answer", "post", write},
            {"/merge-approval", "get", ~w(200 401 403 404 406 422)},
            {"/merge-approval", "post", write}
          ] do
        operation = doc["paths"][base <> path][verb]
        assert operation, "#{verb} #{path} is not documented"
        assert Enum.sort(Map.keys(operation["responses"])) == codes, "#{verb} #{path}"
        assert verb == "get" or operation["requestBody"]["required"]
      end
    end
  end
end
