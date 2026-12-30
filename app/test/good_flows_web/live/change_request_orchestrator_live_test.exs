defmodule GoodFlowsWeb.ChangeRequestOrchestratorLiveTest do
  @moduledoc """
  Builders' questions, their answers and the merge approval on the change
  request page, and what the page offers and refuses the project's
  orchestrator. The signed-in user is a plain member, whom
  `orchestrate!/4` names as the orchestrator.
  """
  use GoodFlowsWeb.ConnCase, async: true

  import Ecto.Query, only: [from: 2]
  import GoodFlows.AccountsFixtures
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.GradingFixtures
  import GoodFlows.ReviewFixtures
  import GoodFlows.SpryFixtures
  import Phoenix.LiveViewTest

  alias GoodFlows.Accounts.AccountUser
  alias GoodFlows.ProjectEvents
  alias GoodFlows.Repo
  alias GoodFlows.Review.Answer
  alias GoodFlows.ScenarioSets.Decision
  alias GoodFlows.StoredChangeFixtures

  @markup ~s(<b>bold</b> <script>alert\(1\)</script>)

  setup :api_setup
  setup :register_and_log_in_user

  setup %{account: account, user: user} do
    membership = account_user_fixture(account, user, :member)
    {_key, token} = api_key_fixture(membership, %{type: :private})
    project = project_fixture(account)

    %{membership: membership, bot_conn: api_conn(token), project: project, slug: project.slug}
  end

  defp orchestrate!(ctx, limits \\ %{}, previous \\ 0, sections \\ %{}) do
    section = Map.put(limits, "user_id", ctx.user.id)
    policy!(ctx.sk_conn, ctx.slug, Map.put(sections, "orchestrator", section), previous)
  end

  defp open_page(ctx, number) do
    path = "/dashboard/accounts/#{ctx.account.slug}/projects/#{ctx.slug}/change-requests/"
    {:ok, view, _html} = live(ctx.conn, path <> "#{number}")
    view
  end

  defp ask!(ctx, number, body) do
    ctx.sk_conn
    |> post_json(cr_path(ctx.slug, number, "/questions"), body)
    |> json_response(201)
    |> get_in(["data", "id"])
  end

  defp reply!(conn, ctx, number, id, body) do
    conn
    |> post_json(cr_path(ctx.slug, number, "/questions/#{id}/answer"), body)
    |> json_response(201)
  end

  defp approve_merge!(ctx, number, body) do
    ctx.bot_conn
    |> post_json(cr_path(ctx.slug, number, "/merge-approval"), body)
    |> json_response(201)
  end

  # Broadcasts a project event as the Listener does after a commit (the
  # SQL sandbox never commits), then waits for the debounced refresh.
  defp project_event(view, ctx) do
    :erlang.trace(view.pid, true, [:receive])

    Phoenix.PubSub.broadcast(
      GoodFlows.PubSub,
      ProjectEvents.topic(ctx.project.id),
      {:project_event, ctx.project.id}
    )

    assert_receive {:trace, _pid, :receive, :refresh}, 2_000
    :erlang.trace(view.pid, false, [:receive])
    render(view)
  end

  defp dom(item), do: "item-" <> String.replace(item["id"], ":", "-")

  defp states(view) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("#questions-panel li")
    |> LazyHTML.attribute("data-state")
  end

  describe "questions and the merge approval" do
    test "appear without a reload, as plain text, naming the orchestrator", ctx do
      orchestrate!(ctx, %{"merge" => "any"})
      number = create_cr(ctx.sk_conn, ctx.slug)["number"]
      ordinary = ask!(ctx, number, %{"question" => "Which name?", "risk" => "ordinary"})
      view = open_page(ctx, number)

      assert has_element?(view, "#question-#{ordinary}-state", "Open")
      refute has_element?(view, "#question-#{ordinary}-state", "Risky")
      refute has_element?(view, "#merge-approval")

      risky =
        ask!(ctx, number, %{"question" => "Drop v1? " <> @markup, "recommendation" => @markup})

      reply!(ctx.bot_conn, ctx, number, ordinary, %{"answer" => @markup, "note" => @markup})
      approve_merge!(ctx, number, %{"note" => @markup})
      project_event(view, ctx)

      assert has_element?(view, "#question-#{risky}-state", "Risky")
      assert has_element?(view, "#question-#{risky}-state", "Open")
      assert has_element?(view, "#question-#{ordinary}-state", "Answered")

      by = "the orchestrator, #{ctx.user.email}"
      assert has_element?(view, "#question-#{ordinary}-answer", "Answered by #{by}")
      assert has_element?(view, "#merge-approval", "Merge approved by #{by}")
      assert has_element?(view, "#merge-approval", "UTC")
      assert has_element?(view, "#questions-answered", "1 of 2 answered")

      for id <- [
            "question-#{risky}-text",
            "question-#{risky}-recommendation",
            "question-#{ordinary}-answer-text",
            "question-#{ordinary}-note",
            "merge-approval-note"
          ] do
        assert has_element?(view, "##{id}", @markup)
        refute has_element?(view, "##{id} *")
      end
    end

    test "open questions come first, and a member's answer does not read as the orchestrator's",
         ctx do
      orchestrate!(ctx)
      number = create_cr(ctx.sk_conn, ctx.slug)["number"]
      answered = ask!(ctx, number, %{"question" => "First?"})
      _open = ask!(ctx, number, %{"question" => "Second?"})
      reply!(ctx.sk_conn, ctx, number, answered, %{"answer" => "Yes"})
      view = open_page(ctx, number)

      assert states(view) == ["open", "answered"]
      assert has_element?(view, "#question-#{answered}-answer", "Answered by ")
      refute has_element?(view, "#question-#{answered}-answer", "orchestrator")
    end

    test "stay on a closed change request, and a page with none shows neither", ctx do
      orchestrate!(ctx, %{"merge" => "any"})
      [quiet, number] = for _ <- 1..2, do: create_cr(ctx.sk_conn, ctx.slug)["number"]
      id = ask!(ctx, number, %{"question" => "Keep v1?"})
      approve_merge!(ctx, number, %{})
      ctx.sk_conn |> post(cr_path(ctx.slug, number, "/close")) |> json_response(200)

      view = open_page(ctx, number)
      assert has_element?(view, "#question-#{id}-text", "Keep v1?")
      assert has_element?(view, "#merge-approval")

      view = open_page(ctx, quiet)
      refute has_element?(view, "#questions-panel")
      refute has_element?(view, "#merge-approval")
    end

    test "long text scrolls in a box the keyboard reaches", ctx do
      number = create_cr(ctx.sk_conn, ctx.slug)["number"]
      long = ask!(ctx, number, %{"question" => String.duplicate("w", 10_000)})
      lines = ask!(ctx, number, %{"question" => "a" <> String.duplicate("\n", 50) <> "b"})
      short = ask!(ctx, number, %{"question" => "Keep v1?"})
      view = open_page(ctx, number)

      assert has_element?(view, "#question-#{long}-text[tabindex='0'][aria-label='Question']")
      assert has_element?(view, "#question-#{lines}-text[tabindex='0']")
      refute has_element?(view, "#question-#{short}-text[tabindex]")
    end
  end

  @sections %{
    "paths" => [%{"glob" => "priv/**", "outcome" => "needs_review"}],
    "size" => %{"max_changed_files" => 1},
    "coverage" => %{"unmapped_areas" => "needs_review"}
  }

  # Change request 1 with a `size`, a `sensitive_path` and two
  # `unmapped_area` items at `head`, and an item for each of `questions`.
  defp items!(ctx, head \\ sha(1), questions \\ []) do
    if head == sha(1) do
      create_cr(ctx.sk_conn, ctx.slug)

      ctx.sk_conn
      |> post_json("/api/v1/projects/#{ctx.slug}/feature-index", %{
        "features" => [feature("db", ["priv/**"])]
      })
      |> json_response(201)
    end

    files = [file("lib/a.ex"), file("lib/b.ex"), file("priv/c.sql")]
    facts!(ctx.sk_conn, ctx.slug, 1, head, files: files)
    claims!(ctx.sk_conn, ctx.slug, 1, head, %{"cr" => 1, "questions" => questions})
    packet = packet(ctx.sk_conn, ctx.slug, 1)
    %{size: item!(packet, "size"), path: item!(packet, "sensitive_path")}
  end

  # A change request whose intent set waits for approval.
  defp intent_set!(ctx) do
    StoredChangeFixtures.approved_change!(ctx.project, ctx.sk_key, "add-export")
    number = create_cr(ctx.sk_conn, ctx.slug, %{"change_id" => "add-export"})["number"]

    ctx.sk_conn
    |> post_json(cr_path(ctx.slug, number, "/scenario-sets"), set_body(intent_fm("add-export")))
    |> json_response(201)

    number
  end

  describe "what the page offers the orchestrator" do
    test "an item its limit refuses has no actions and says why; the others keep theirs", ctx do
      orchestrate!(ctx, %{}, 0, @sections)
      %{size: size, path: path} = items!(ctx)
      view = open_page(ctx, 1)

      assert has_element?(view, "##{dom(size)}-approve")
      assert has_element?(view, "##{dom(size)}-request_change")
      assert has_element?(view, "#bulk-unmapped_area")
      refute has_element?(view, "##{dom(path)} button")

      who = "##{dom(path)}-who"
      assert has_element?(view, who, "The project's orchestrator limit refuses this")
      assert has_element?(view, who, "orchestrator.answer_reviews is ordinary")

      orchestrate!(ctx, %{"answer_reviews" => "none"}, 1, @sections)
      project_event(view, ctx)

      refute has_element?(view, "#review-panel button")
      assert has_element?(view, "##{dom(size)}-who", "orchestrator.answer_reviews is none")

      # A click sent before the page dropped its button.
      render_click(view, "approve", %{"item" => size["id"], "head" => sha(1)})
      assert has_element?(view, "#flash-error", "orchestrator.answer_reviews is none")
      assert Repo.aggregate(Answer, :count) == 0

      orchestrate!(ctx, %{"answer_reviews" => "any"}, 2, @sections)
      project_event(view, ctx)
      assert has_element?(view, "##{dom(path)}-approve")
    end

    test "an orchestrator that became an admin is offered nothing", ctx do
      orchestrate!(ctx, %{"answer_reviews" => "any"}, 0, @sections)
      %{size: size} = items!(ctx)

      Repo.update_all(from(a in AccountUser, where: a.id == ^ctx.membership.id),
        set: [role: :admin]
      )

      view = open_page(ctx, 1)

      refute has_element?(view, "#review-panel button")
      assert has_element?(view, "##{dom(size)}-who", "orchestrator.user_id")
    end

    test "the limits bind no other member", ctx do
      orchestrate!(ctx, %{"answer_reviews" => "none"}, 0, @sections)
      %{path: path} = items!(ctx)
      other = user_fixture()
      account_user_fixture(ctx.account, other, :member)
      view = open_page(%{ctx | conn: log_in_user(build_conn(), other)}, 1)

      assert has_element?(view, "##{dom(path)}-approve")
    end

    test "none hides the decision on an intent set", ctx do
      sections = %{"scenarios" => %{"require_approved_intent" => true}}
      orchestrate!(ctx, %{}, 0, sections)
      number = intent_set!(ctx)
      view = open_page(ctx, number)
      assert has_element?(view, "#qa-set-intent-decide")

      orchestrate!(ctx, %{"answer_reviews" => "none"}, 1, sections)
      project_event(view, ctx)
      refute has_element?(view, "#qa-set-intent-decide")
      assert has_element?(view, "#qa-set-intent-who", "orchestrator.answer_reviews is none")
    end
  end

  describe "withdrawing, which the orchestrator's limit does not cover" do
    # Change request 1 with an approved `sensitive_path` item and a
    # `question` item with a choice, both answered by the owner.
    setup ctx do
      orchestrate!(ctx, %{}, 0, @sections)

      question = %{
        "id" => "q1",
        "text" => "Keep it?",
        "options" => ["keep", "drop"],
        "recommendation" => "keep"
      }

      items!(ctx, sha(1), [question])
      packet = packet(ctx.sk_conn, ctx.slug, 1)
      [path, question] = for kind <- ~w(sensitive_path question), do: item!(packet, kind)

      for {item, body} <- [
            {path, %{"answer" => "approve"}},
            {question, %{"answer" => "choose", "option" => "keep"}}
          ] do
        body = Map.put(body, "head", sha(1))
        ctx.sk_conn |> answer(ctx.slug, 1, item["id"], body) |> json_response(201)
      end

      %{path: path, question: question}
    end

    defp current_answer(ctx, item) do
      packet = packet(ctx.sk_conn, ctx.slug, 1)
      Enum.find(packet["items"], &(&1["id"] == item["id"]))["answer"]
    end

    test "an item the limit refuses offers only that, and then nothing", ctx do
      view = open_page(ctx, 1)

      for {item, label} <- [{ctx.path, "Unapprove"}, {ctx.question, "Withdraw choice"}] do
        button = "##{dom(item)}-unapprove"
        assert has_element?(view, button, label)
        refute has_element?(view, "##{dom(item)} button:not(#{button})")
        assert has_element?(view, "##{dom(item)}-who", "orchestrator.answer_reviews is ordinary")
        assert has_element?(view, "##{dom(item)}-who", "You can still withdraw")

        view |> element(button) |> render_click()

        assert current_answer(ctx, item) == nil
        refute has_element?(view, "#flash-error")
        refute has_element?(view, "##{dom(item)} button")
        refute has_element?(view, "##{dom(item)}-who", "You can still withdraw")
      end

      assert Repo.aggregate(Answer, :count) == 2
    end

    test "a click sent straight to the handler withdraws under none, and as an admin", ctx do
      view = open_page(ctx, 1)
      orchestrate!(ctx, %{"answer_reviews" => "none"}, 1, @sections)
      project_event(view, ctx)
      render_click(view, "unapprove", %{"item" => ctx.path["id"], "head" => sha(1)})
      assert current_answer(ctx, ctx.path) == nil

      Repo.update_all(from(a in AccountUser, where: a.id == ^ctx.membership.id),
        set: [role: :admin]
      )

      project_event(view, ctx)
      render_click(view, "unapprove", %{"item" => ctx.question["id"], "head" => sha(1)})
      assert current_answer(ctx, ctx.question) == nil
      refute has_element?(view, "#flash-error")
    end

    test "every action that stores an answer stays refused when sent directly", ctx do
      view = open_page(ctx, 1)
      for item <- [ctx.path, ctx.question], do: withdraw!(view, item)

      render_click(view, "approve", %{"item" => ctx.path["id"], "head" => sha(1)})
      assert has_element?(view, "#flash-error", "orchestrator.answer_reviews is ordinary")

      for {item, answer} <- [
            {ctx.path, "approve"},
            {ctx.path, "request_change"},
            {ctx.question, "choose"},
            {ctx.question, "request_change"}
          ] do
        render_click(view, "open_answer", %{"item" => item["id"], "answer" => answer})
        refute has_element?(view, "[role=dialog][aria-modal]")
      end

      orchestrate!(ctx, %{"answer_reviews" => "none"}, 1, @sections)
      project_event(view, ctx)
      render_click(view, "open_bulk", %{"kind" => "unmapped_area"})
      refute has_element?(view, "[role=dialog][aria-modal]")

      assert Repo.aggregate(Answer, :count) == 2
      for item <- [ctx.path, ctx.question], do: assert(current_answer(ctx, item) == nil)
    end

    test "re-apply stays refused when sent directly", ctx do
      items!(ctx, sha(2))
      view = open_page(ctx, 1)
      item = item!(packet(ctx.sk_conn, ctx.slug, 1), "sensitive_path")
      assert item["earlier_answer"]["reapplicable"]

      refute has_element?(view, "##{dom(item)} button")
      render_click(view, "open_reapply", %{"item" => item["id"]})
      refute has_element?(view, "[role=dialog][aria-modal]")
      render_click(view, "open_reapply", %{})
      refute has_element?(view, "[role=dialog][aria-modal]")
      assert Repo.aggregate(Answer, :count) == 2
    end

    defp withdraw!(view, item),
      do: view |> element("##{dom(item)}-unapprove") |> render_click()
  end

  # The limit is tightened while the page still shows the action.
  describe "a refusal keeps the page up, names the setting and stores nothing" do
    defp assert_refused(view, stored \\ 0) do
      assert has_element?(view, "#flash-error", "orchestrator.answer_reviews is none")
      assert has_element?(view, "#change-request-title")
      refute has_element?(view, "[role=dialog]")
      assert Repo.aggregate(Answer, :count) == stored
      assert Repo.aggregate(Decision, :count) == 0
    end

    setup ctx do
      orchestrate!(ctx, %{"answer_reviews" => "any"}, 0, @sections)
      :ok
    end

    defp tighten!(ctx), do: orchestrate!(ctx, %{"answer_reviews" => "none"}, 1, @sections)

    test "one-click approve", ctx do
      %{size: size} = items!(ctx)
      view = open_page(ctx, 1)
      tighten!(ctx)
      view |> element("##{dom(size)}-approve") |> render_click()
      assert_refused(view)
    end

    test "the answer dialog", ctx do
      %{path: path} = items!(ctx)
      view = open_page(ctx, 1)
      view |> element("##{dom(path)}-request_change") |> render_click()
      tighten!(ctx)
      view |> form("#answer-form", %{"answer" => %{"note" => "Redo it"}}) |> render_submit()
      assert_refused(view)
    end

    test "bulk approve", ctx do
      items!(ctx)
      view = open_page(ctx, 1)
      view |> element("#bulk-unmapped_area") |> render_click()
      tighten!(ctx)
      view |> form("#bulk-form") |> render_submit()
      assert_refused(view)
    end

    test "re-apply", ctx do
      %{size: size} = items!(ctx)
      body = %{"head" => sha(1), "answer" => "approve"}
      ctx.sk_conn |> answer(ctx.slug, 1, size["id"], body) |> json_response(201)
      items!(ctx, sha(2))
      view = open_page(ctx, 1)
      view |> element("##{dom(size)}-reapply") |> render_click()
      tighten!(ctx)
      view |> form("#reapply-form") |> render_submit()
      assert_refused(view, 1)
    end

    for answer <- ~w(approve reject) do
      test "#{answer} on an intent set", ctx do
        sections = %{"scenarios" => %{"require_approved_intent" => true}}
        orchestrate!(ctx, %{"answer_reviews" => "any"}, 1, sections)
        view = open_page(ctx, intent_set!(ctx))
        orchestrate!(ctx, %{"answer_reviews" => "none"}, 2, sections)

        view
        |> form("#qa-set-intent-decision-form", %{"set_decision" => %{"note" => "Redo it"}})
        |> render_submit(%{"answer" => unquote(answer)})

        assert_refused(view)
      end
    end
  end
end
