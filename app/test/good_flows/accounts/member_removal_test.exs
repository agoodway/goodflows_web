defmodule GoodFlows.Accounts.MemberRemovalTest do
  @moduledoc """
  Removing a member: their API keys go first, in the same transaction, so
  removal works whatever order Postgres runs the foreign key actions in,
  and a failed removal changes nothing.

  Not async: the tests alter `api_keys` and `account_users` inside their
  sandbox transaction, which locks both tables until the test ends.
  """
  use GoodFlowsWeb.ConnCase, async: false

  import Ecto.Query
  import GoodFlows.AccountsFixtures
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.ReviewFixtures
  import GoodFlows.SpryFixtures

  alias GoodFlows.Accounts
  alias GoodFlows.Accounts.{AccountUser, ApiKey}
  alias GoodFlows.Caches.Keys
  alias GoodFlows.Repo

  setup :api_setup

  setup ctx do
    project = project_fixture(ctx.account)
    {bot, bot_conn, bot_key} = member(ctx.account)
    {builder, builder_conn, builder_key} = member(ctx.account)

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

  # The builder opens a change request and asks a question; the bot, the
  # orchestrator, answers it and approves the merge. All of it is written
  # in the test's transaction, the one the removal runs in.
  defp write_records!(ctx) do
    policy!(ctx.sk_conn, ctx.slug, %{
      "orchestrator" => %{"user_id" => ctx.bot.user_id, "merge" => "any"}
    })

    number = create_cr(ctx.builder_conn, ctx.slug)["number"]

    %{"data" => %{"id" => question_id}} =
      ctx.builder_conn
      |> post_json(cr_path(ctx.slug, number, "/questions"), %{
        "question" => "Keep v1?",
        "risk" => "ordinary"
      })
      |> json_response(201)

    ctx.bot_conn
    |> post_json(cr_path(ctx.slug, number, "/questions/#{question_id}/answer"), %{
      "answer" => "Keep it"
    })
    |> json_response(201)

    ctx.bot_conn
    |> post_json(cr_path(ctx.slug, number, "/merge-approval"), %{"note" => "Ship it"})
    |> json_response(201)

    %{number: number, question_id: question_id}
  end

  defp authors(ctx, %{number: number, question_id: question_id}) do
    %{rows: [cr]} =
      Repo.query!(
        """
        SELECT opened_by_account_user_id, opened_by_api_key_id FROM change_requests
        WHERE project_id = $1 AND number = $2
        """,
        [Ecto.UUID.dump!(ctx.project.id), number]
      )

    %{rows: [question]} =
      Repo.query!(
        """
        SELECT question, asked_by_account_user_id, asked_by_api_key_id,
               answer, answered_by_account_user_id, answered_by_api_key_id
        FROM change_request_questions WHERE id = $1
        """,
        [Ecto.UUID.dump!(question_id)]
      )

    %{rows: [approval]} =
      Repo.query!(
        """
        SELECT a.note, a.account_user_id, a.api_key_id FROM merge_approvals a
        JOIN change_requests cr ON cr.id = a.change_request_id
        WHERE cr.project_id = $1 AND cr.number = $2
        """,
        [Ecto.UUID.dump!(ctx.project.id), number]
      )

    %{change_request: cr, question: question, approval: approval}
  end

  defp uuid(id), do: Ecto.UUID.dump!(id)

  defp keys_of(account_user),
    do: Repo.all(from k in ApiKey, where: k.account_user_id == ^account_user.id)

  # The ON DELETE action triggers on account_users, in the order Postgres
  # fires them: by trigger name, compared byte by byte.
  defp delete_actions_in_firing_order do
    Repo.query!("""
    SELECT c.conname FROM pg_trigger t
    JOIN pg_constraint c ON c.oid = t.tgconstraint
    JOIN pg_proc p ON p.oid = t.tgfoid
    WHERE t.tgrelid = 'account_users'::regclass
      AND c.contype = 'f' AND c.confrelid = 'account_users'::regclass
      AND p.proname LIKE 'RI\\_FKey\\_%\\_del'
    ORDER BY t.tgname COLLATE "C"
    """).rows
    |> List.flatten()
  end

  defp constraint_def(name) do
    %{rows: [[definition]]} =
      Repo.query!("SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conname = $1", [
        name
      ])

    definition
  end

  test "removal succeeds when the api_keys cascade fires after every other action", ctx do
    before = constraint_def("api_keys_account_user_id_fkey")

    # Recreated in the test's transaction, the constraint gets the newest
    # triggers; the sandbox rollback restores the original.
    Repo.query!("ALTER TABLE api_keys DROP CONSTRAINT api_keys_account_user_id_fkey")

    Repo.query!("""
    ALTER TABLE api_keys ADD CONSTRAINT api_keys_account_user_id_fkey
    FOREIGN KEY (account_user_id) REFERENCES account_users(id) ON DELETE CASCADE
    """)

    # Its generated trigger name embeds an OID, which need not sort last, so
    # rename the delete action to a name that does.
    %{rows: [[trigger]]} =
      Repo.query!("""
      SELECT t.tgname FROM pg_trigger t
      JOIN pg_constraint c ON c.oid = t.tgconstraint
      JOIN pg_proc p ON p.oid = t.tgfoid
      WHERE t.tgrelid = 'account_users'::regclass
        AND c.conname = 'api_keys_account_user_id_fkey'
        AND p.proname LIKE 'RI\\_FKey\\_%\\_del'
      """)

    Repo.query!(
      ~s(ALTER TRIGGER "#{trigger}" ON account_users RENAME TO "~~api_keys_cascade_last")
    )

    assert constraint_def("api_keys_account_user_id_fkey") == before
    assert List.last(delete_actions_in_firing_order()) == "api_keys_account_user_id_fkey"

    written = write_records!(ctx)

    for member <- [ctx.builder, ctx.bot] do
      user = Repo.preload(member, :user).user
      assert {:ok, _removed} = Accounts.remove_user_from_account(ctx.account, user)
      assert keys_of(member) == []
      refute Repo.get(AccountUser, member.id)
    end

    assert authors(ctx, written) == %{
             change_request: [nil, nil],
             question: ["Keep v1?", nil, nil, "Keep it", nil, nil],
             approval: ["Ship it", nil, nil]
           }
  end

  test "removal deletes every key the membership owns, whatever its project or status", ctx do
    other_project = project_fixture(ctx.account)
    {:ok, {project_key, _}} = Keys.mint(ctx.builder, ctx.project, %{"access" => "read_write"})
    {:ok, {other_key, _}} = Keys.mint(ctx.builder, other_project, %{"access" => "read"})
    {revoked, _} = api_key_fixture(ctx.builder, %{type: :private})
    {expired, _} = api_key_fixture(ctx.builder, %{type: :private})

    revoked |> Ecto.Changeset.change(status: :revoked) |> Repo.update!()

    expired
    |> Ecto.Changeset.change(expires_at: DateTime.add(DateTime.utc_now(:second), -60))
    |> Repo.update!()

    # Without the cascade, only removal's own step can delete the keys.
    Repo.query!("""
    ALTER TABLE api_keys DROP CONSTRAINT api_keys_account_user_id_fkey,
    ADD CONSTRAINT api_keys_account_user_id_fkey
    FOREIGN KEY (account_user_id) REFERENCES account_users(id)
    """)

    ids = [ctx.builder_key.id, project_key.id, other_key.id, revoked.id, expired.id]
    assert ids |> Enum.sort() == ctx.builder |> keys_of() |> Enum.map(& &1.id) |> Enum.sort()

    user = Repo.preload(ctx.builder, :user).user
    assert {:ok, _removed} = Accounts.remove_user_from_account(ctx.account, user)
    assert keys_of(ctx.builder) == []
    assert Repo.get(ApiKey, ctx.bot_key.id)
  end

  test "a removal whose membership delete fails keeps the membership, its keys and records",
       ctx do
    written = write_records!(ctx)
    kept = authors(ctx, written)

    Repo.query!("""
    CREATE FUNCTION refuse_account_user_delete() RETURNS trigger AS $$
    BEGIN
      RAISE EXCEPTION 'membership delete refused by test';
    END;
    $$ LANGUAGE plpgsql
    """)

    Repo.query!("""
    CREATE TRIGGER refuse_account_user_delete BEFORE DELETE ON account_users
    FOR EACH ROW EXECUTE FUNCTION refuse_account_user_delete()
    """)

    user = Repo.preload(ctx.builder, :user).user

    error =
      assert_raise Postgrex.Error, fn ->
        Accounts.remove_user_from_account(ctx.account, user)
      end

    assert error.postgres.message == "membership delete refused by test"
    assert Repo.get(AccountUser, ctx.builder.id)
    assert [%ApiKey{id: key_id}] = keys_of(ctx.builder)
    assert key_id == ctx.builder_key.id
    assert authors(ctx, written) == kept
    assert kept.change_request == [uuid(ctx.builder.id), uuid(ctx.builder_key.id)]
  end
end
