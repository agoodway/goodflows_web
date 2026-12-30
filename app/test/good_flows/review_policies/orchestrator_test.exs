defmodule GoodFlows.ReviewPolicies.OrchestratorTest do
  use GoodFlows.DataCase, async: true

  import GoodFlows.AccountsFixtures
  import GoodFlows.SpryFixtures

  alias GoodFlows.Accounts
  alias GoodFlows.ReviewPolicies
  alias GoodFlows.ReviewPolicies.Orchestrator

  @any %{
    "approve_changes" => "any",
    "merge" => "any",
    "answer_questions" => "any",
    "answer_reviews" => "any"
  }
  @decisions [
    {:approve_changes, %{size: "small", door: "two_way"}},
    {:merge, "two_way"},
    {:answer_questions, :ordinary},
    {:answer_reviews, :ordinary}
  ]

  setup do
    account = account_fixture()
    admin = account_user_fixture(account, user_fixture(), :admin)
    {key, _token} = api_key_fixture(admin, %{type: :private})
    bot = account_user_fixture(account, user_fixture(), :member)
    person = account_user_fixture(account, user_fixture(), :member)
    %{admin: admin, key: key, bot: bot, person: person, project: project_fixture(account)}
  end

  defp policy!(ctx, section) do
    {:ok, :created, _version} =
      ReviewPolicies.write(ctx.project, ctx.admin, ctx.key, %{
        "previous_version" => ReviewPolicies.current(ctx.project).version,
        "policy" => %{"format" => "review-policy/1", "orchestrator" => section}
      })
  end

  defp allow(ctx, account_user, decision),
    do: ctx.project.id |> Orchestrator.for_member(account_user) |> Orchestrator.allow(decision)

  defp named(ctx, limits \\ %{}), do: Map.put(limits, "user_id", ctx.bot.user_id)

  test "without a user_id no member is the orchestrator and the limits do nothing", ctx do
    none = Map.new(@any, fn {key, _any} -> {key, "none"} end)

    for prepare <- [fn -> :version_0 end, fn -> policy!(ctx, none) end] do
      prepare.()
      assert Orchestrator.for_member(ctx.project.id, ctx.bot) == nil
      for decision <- @decisions, do: assert(allow(ctx, ctx.bot, decision) == :ok)
    end
  end

  test "the limits bind the named member in that project and nobody else", ctx do
    policy!(ctx, named(ctx, Map.new(@any, fn {key, _any} -> {key, "none"} end)))

    assert Orchestrator.for_member(ctx.project.id, ctx.bot)

    for {setting, _subject} = decision <- @decisions do
      assert {:error, {:orchestrator_forbidden, {^setting, "none"}}} =
               allow(ctx, ctx.bot, decision)

      for other <- [ctx.person, ctx.admin], do: assert(allow(ctx, other, decision) == :ok)
    end

    elsewhere = project_fixture(Repo.preload(ctx.bot, :account).account)
    assert Orchestrator.for_member(elsewhere.id, ctx.bot) == nil
  end

  test "a user_id written in capitals names the same member", ctx do
    policy!(ctx, %{"user_id" => String.upcase(ctx.bot.user_id)})
    assert Orchestrator.for_member(ctx.project.id, ctx.bot)
  end

  test "each value allows exactly the decisions it names", ctx do
    changes = for size <- ~w(small project), door <- ~w(two_way one_way), do: {size, door}
    subject = fn {size, door} -> %{size: size, door: door} end

    table = [
      {:approve_changes, "none", changes, [], subject},
      {:approve_changes, "small_two_way", changes, [{"small", "two_way"}], subject},
      {:approve_changes, "two_way", changes, [{"small", "two_way"}, {"project", "two_way"}],
       subject},
      {:approve_changes, "any", changes, changes, subject},
      {:merge, "none", ["two_way", "one_way", nil], [], & &1},
      {:merge, "two_way", ["two_way", "one_way", nil], ["two_way"], & &1},
      {:merge, "any", ["two_way", "one_way", nil], ["two_way", "one_way", nil], & &1}
    ]

    risks =
      for setting <- [:answer_questions, :answer_reviews],
          {value, allowed} <- [
            {"none", []},
            {"ordinary", [:ordinary]},
            {"any", [:ordinary, :risky]}
          ],
          do: {setting, value, [:ordinary, :risky], allowed, & &1}

    for {setting, value, subjects, allowed, build} <- table ++ risks do
      policy!(ctx, named(ctx, Map.put(@any, Atom.to_string(setting), value)))

      got = Enum.filter(subjects, &(allow(ctx, ctx.bot, {setting, build.(&1)}) == :ok))
      assert got == allowed, "#{setting} #{value} allowed #{inspect(got)}"
    end
  end

  test "the defaults allow any two-way change and ordinary answers", ctx do
    policy!(ctx, named(ctx))

    assert allow(ctx, ctx.bot, {:approve_changes, %{size: "project", door: "two_way"}}) == :ok
    assert allow(ctx, ctx.bot, {:merge, "two_way"}) == :ok
    assert allow(ctx, ctx.bot, {:answer_questions, :ordinary}) == :ok
    assert allow(ctx, ctx.bot, {:answer_reviews, :ordinary}) == :ok

    assert {:error, _} =
             allow(ctx, ctx.bot, {:approve_changes, %{size: "small", door: "one_way"}})

    assert {:error, _} = allow(ctx, ctx.bot, {:merge, nil})
    assert {:error, _} = allow(ctx, ctx.bot, {:answer_questions, :risky})
    assert {:error, _} = allow(ctx, ctx.bot, {:answer_reviews, :risky})
  end

  test "an orchestrator made admin or owner later is refused under every limit", ctx do
    policy!(ctx, named(ctx, @any))
    for decision <- @decisions, do: assert(allow(ctx, ctx.bot, decision) == :ok)

    for role <- [:admin, :owner] do
      {:ok, promoted} = Accounts.update_account_user_role(ctx.bot, role)

      # ctx.bot still says :member, as a session loaded before the change does.
      for account_user <- [promoted, ctx.bot], decision <- @decisions do
        assert {:error, {:orchestrator_forbidden, :admin}} = allow(ctx, account_user, decision)
      end
    end
  end

  test "a refusal names the setting that refused and its value" do
    message = Orchestrator.refusal({:answer_reviews, "ordinary"})
    assert message =~ "orchestrator.answer_reviews"
    assert message =~ "ordinary"
    assert Orchestrator.refusal(:admin) =~ "orchestrator.user_id"
  end
end
