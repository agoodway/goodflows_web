defmodule GoodFlows.StoredChanges.DashboardPushTest do
  # A pending push started by a dashboard save belongs to the membership
  # that saved it (change-artifacts, add-change-editing D22).
  use GoodFlowsWeb.ConnCase, async: true

  import GoodFlows.AccountsFixtures
  import GoodFlows.ChangeRequestFixtures, only: [post_json: 3]
  import GoodFlows.SpryFixtures
  import GoodFlows.StoredChangeFixtures, only: [change_md: 1]

  alias GoodFlows.Accounts
  alias GoodFlows.Caches.ObjectStore.Fake
  alias GoodFlows.ProjectEvents.Event
  alias GoodFlows.Repo
  alias GoodFlows.Review
  alias GoodFlows.StoredChanges
  alias GoodFlows.StoredChanges.{PendingPush, Version}

  @png "PNG bytes of the login screen"
  @mp4 "MP4 bytes of the login bug"
  @dirty %{"commit" => nil, "branch" => nil, "dirty" => true}

  setup :api_setup

  setup ctx do
    project = project_fixture(ctx.account)
    user = user_fixture()
    member = account_user_fixture(ctx.account, user, :member)
    {member_key, member_sk} = api_key_fixture(member, %{type: :private})
    other = account_user_fixture(ctx.account, user_fixture(), :member)

    {:ok, _change} =
      StoredChanges.create(project, ctx.sk_key, %{"id" => "add-login", "title" => "Log in"})

    %{
      project: project,
      user: user,
      member: member,
      member_key: member_key,
      member_conn: api_conn(member_sk),
      saver: Review.dashboard_actor(member),
      other_saver: Review.dashboard_actor(other)
    }
  end

  defp sha(bytes), do: :sha256 |> :crypto.hash(bytes) |> Base.encode16(case: :lower)

  defp decl(path, bytes, type),
    do: %{
      "path" => path,
      "size" => byte_size(bytes),
      "content_type" => type,
      "sha256" => sha(bytes)
    }

  defp body(extra \\ "") do
    %{
      "files" => %{"change.md" => change_md("add-login") <> extra},
      "source" => @dirty,
      "base_version" => 0,
      "artifacts" => [
        decl("artifacts/login.png", @png, "image/png"),
        decl("artifacts/bug/repro.mp4", @mp4, "video/mp4")
      ]
    }
  end

  defp upload(%{uploads: uploads}, bytes) do
    upload = Enum.find(uploads, &(&1.sha256 == sha(bytes)))
    assert upload, "no upload for #{sha(bytes)}"
    :ok = Fake.put(upload.url, upload.headers, bytes)
  end

  defp api_commit(conn, ctx, push_id),
    do:
      post_json(
        conn,
        "/api/v1/projects/#{ctx.project.slug}/changes/pushes/#{push_id}/commit",
        %{}
      )

  defp versions_count, do: Repo.aggregate(Version, :count)

  test "a failed upload keeps the dashboard save committable, and saving again reuses the push",
       ctx do
    assert {:ok, :pending, pending} =
             StoredChanges.push(ctx.project, ctx.saver, "add-login", body())

    assert length(pending.uploads) == 2
    upload(pending, @png)

    assert {:error, {:uploads_missing, ["artifacts/bug/repro.mp4"]}} =
             StoredChanges.commit(ctx.project, ctx.saver, pending.push_id)

    assert versions_count() == 0

    assert {:ok, :pending, again} =
             StoredChanges.push(ctx.project, ctx.saver, "add-login", body())

    assert again.push_id == pending.push_id
    assert [%{sha256: mp4}] = again.uploads
    assert mp4 == sha(@mp4)
    upload(again, @mp4)

    assert {:ok, :created, version, nil} =
             StoredChanges.commit(ctx.project, ctx.saver, pending.push_id)

    assert version.version == 1
    assert version.account_user_id == ctx.member.id
    assert version.api_key_id == nil
    assert {version.commit, version.branch, version.dirty} == {nil, nil, true}
    assert length(version.artifacts) == 2

    assert {:ok, :created, repeated, nil} =
             StoredChanges.commit(ctx.project, ctx.saver, pending.push_id)

    assert repeated.id == version.id
    assert versions_count() == 1

    event = Repo.get_by!(Event, project_id: ctx.project.id, type: "change_pushed")
    assert {event.actor_membership_id, event.actor_key_id} == {ctx.member.id, nil}
    assert event.actor_channel == "dashboard"
  end

  test "every API key's commit of a dashboard push is 404, the saver's own key included", ctx do
    assert {:ok, :pending, pending} =
             StoredChanges.push(ctx.project, ctx.saver, "add-login", body())

    upload(pending, @png)
    upload(pending, @mp4)

    assert ctx.member_conn |> api_commit(ctx, pending.push_id) |> json_response(404)
    assert ctx.sk_conn |> api_commit(ctx, pending.push_id) |> json_response(404)
    assert ctx.pk_conn |> api_commit(ctx, pending.push_id) |> json_response(403)

    assert {:error, :not_found} =
             StoredChanges.commit(ctx.project, ctx.member_key, pending.push_id)

    assert versions_count() == 0

    assert {:ok, :created, _version, nil} =
             StoredChanges.commit(ctx.project, ctx.saver, pending.push_id)
  end

  test "only the member who saved resends or commits the dashboard push", ctx do
    assert {:ok, :pending, pending} =
             StoredChanges.push(ctx.project, ctx.saver, "add-login", body())

    assert {:error, :not_found} =
             StoredChanges.commit(ctx.project, ctx.other_saver, pending.push_id)

    assert {:ok, :pending, others} =
             StoredChanges.push(ctx.project, ctx.other_saver, "add-login", body())

    assert others.push_id != pending.push_id

    assert {:ok, :pending, keyed} =
             StoredChanges.push(ctx.project, ctx.member_key, "add-login", body())

    assert keyed.push_id not in [pending.push_id, others.push_id]

    assert {:error, :not_found} = StoredChanges.commit(ctx.project, ctx.saver, keyed.push_id)

    assert {:ok, :pending, mine} = StoredChanges.push(ctx.project, ctx.saver, "add-login", body())
    assert mine.push_id == pending.push_id
  end

  test "the membership is checked again at commit", ctx do
    assert {:ok, :pending, pending} =
             StoredChanges.push(ctx.project, ctx.saver, "add-login", body())

    upload(pending, @png)
    upload(pending, @mp4)

    {:ok, _removed} = Accounts.remove_user_from_account(ctx.account, ctx.user)

    assert {:error, :not_found} = StoredChanges.commit(ctx.project, ctx.saver, pending.push_id)
    assert versions_count() == 0
  end

  # A member removed between the save's checks and its write: the actor
  # still names the membership, which is gone.
  test "a dashboard push by a removed member stores nothing, with or without artifacts", ctx do
    Repo.delete!(ctx.member)

    assert {:error, :not_found} =
             StoredChanges.push(ctx.project, ctx.saver, "add-login", %{
               "files" => %{"change.md" => change_md("add-login")},
               "source" => @dirty,
               "base_version" => 0
             })

    assert {:error, :not_found} = StoredChanges.push(ctx.project, ctx.saver, "add-login", body())
    assert versions_count() == 0
    assert Repo.aggregate(PendingPush, :count) == 0
  end

  test "a commit whose member is gone stores nothing even while the pending push remains", ctx do
    assert {:ok, :pending, pending} =
             StoredChanges.push(ctx.project, ctx.saver, "add-login", body())

    upload(pending, @png)
    upload(pending, @mp4)

    # Foreign keys are off for the rest of this test's transaction, so the
    # pending push outlives its membership, as in a removal racing the
    # commit; only the commit's own check of the membership stops it.
    Repo.query!("SET LOCAL session_replication_role = replica")
    Repo.delete!(ctx.member)

    assert {:error, :not_found} = StoredChanges.commit(ctx.project, ctx.saver, pending.push_id)
    assert versions_count() == 0
  end

  test "a resend with nothing missing stores the version, and a later commit answers as it did",
       ctx do
    assert {:ok, :pending, pending} =
             StoredChanges.push(ctx.project, ctx.saver, "add-login", body())

    upload(pending, @png)
    upload(pending, @mp4)

    assert {:ok, :created, resent, nil} =
             StoredChanges.push(ctx.project, ctx.saver, "add-login", body())

    assert {:ok, :created, committed, nil} =
             StoredChanges.commit(ctx.project, ctx.saver, pending.push_id)

    assert committed.id == resent.id
    assert versions_count() == 1
  end
end
