defmodule GoodFlowsWeb.Api.V1.StoredChangeValidationTest do
  # add-server-change-validation, stored-changes slice: every push stores a
  # validation result, the gates validate again, POST /changes/validate,
  # and validity on the reads. Scenario numbers are qa-scenarios.md's.
  use GoodFlowsWeb.ConnCase, async: true

  import Ecto.Query
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.SpryFixtures
  import OpenApiSpex.TestAssertions

  alias GoodFlows.Caches.ObjectStore.Fake
  alias GoodFlows.ChangeValidationFixture, as: Fixture
  alias GoodFlows.ProjectEvents.Event
  alias GoodFlows.Repo
  alias GoodFlows.StoredChanges.{Change, Version}
  alias GoodFlowsWeb.ApiSpec

  setup :api_setup

  setup ctx, do: %{project: project_fixture(ctx.account)}

  @dropped "The push source is stored as given"

  defp api(ctx, suffix), do: "/api/v1/projects/#{ctx.project.slug}#{suffix}"

  defp upload(ctx, specs \\ Fixture.specs(), commit \\ Fixture.commit()) do
    ctx.sk_conn
    |> put_json(api(ctx, "/specs"), %{
      "commit" => commit,
      "files" => specs,
      "archived" => ["add-stored-changes"]
    })
  end

  # The fixture specs without requirement "The push source is stored as given".
  defp broken_specs do
    Map.update!(Fixture.specs(), "goodflows/specs/stored-changes/spec.md", fn text ->
      broken = Regex.replace(~r/### Requirement: #{@dropped}\n.*?(?=\n### )/s, text, "")
      assert broken != text
      broken
    end)
  end

  defp create(ctx, id),
    do: ctx.sk_conn |> post_json(api(ctx, "/changes"), %{"id" => id, "title" => id})

  defp latest(ctx, id) do
    case Repo.get_by(Change, project_id: ctx.project.id, change_id: id) do
      %Change{latest_version: n} -> n || 0
      nil -> 0
    end
  end

  defp push_files(ctx, id, files, extra \\ %{}) do
    if latest(ctx, id) == 0, do: create(ctx, id)
    body = Map.merge(Fixture.push_body(files, latest(ctx, id)), extra)
    ctx.sk_conn |> post_json(api(ctx, "/changes/#{id}/versions"), body)
  end

  defp move(conn, ctx, id, body), do: post_json(conn, api(ctx, "/changes/#{id}/state"), body)

  defp decl(bytes),
    do: %{
      "path" => "artifacts/shot.png",
      "size" => byte_size(bytes),
      "content_type" => "image/png",
      "sha256" => :sha256 |> :crypto.hash(bytes) |> Base.encode16(case: :lower)
    }

  defp upload_artifact(pending, bytes) do
    [upload] = pending["data"]["uploads"]
    :ok = Fake.put(upload["url"], upload["headers"], bytes)
  end

  defp commit(ctx, push_id),
    do: ctx.sk_conn |> post_json(api(ctx, "/changes/pushes/#{push_id}/commit"), %{})

  # Stores `bytes` as an artifact of a version of change `id`; returns the commit's body.
  defp store_artifact(ctx, id, bytes) do
    pending =
      push_files(ctx, id, Fixture.change(id), %{"artifacts" => [decl(bytes)]})
      |> json_response(202)

    upload_artifact(pending, bytes)
    commit(ctx, pending["data"]["push_id"]) |> json_response(201)
  end

  defp read(ctx, id), do: ctx.sk_conn |> get(api(ctx, "/changes/#{id}")) |> json_response(200)

  defp updated_at(ctx, id),
    do: Repo.get_by!(Change, project_id: ctx.project.id, change_id: id).updated_at

  defp error_files(validation),
    do: validation["errors"] |> Enum.map(& &1["path"]) |> Enum.uniq() |> Enum.sort()

  defp bad_files do
    Fixture.change("bad-one")
    |> Map.update!("specs/stored-changes/spec.md", fn text ->
      text
      |> String.replace(
        "### Requirement: A change is created in Backlog before it has content\nRefs: D1, D20, D24, D31, D38, G1\n",
        "### Requirement: A change is created in Backlog before it has content\n"
      )
      |> Kernel.<>(
        "\n## MODIFIED Requirements\n\n### Requirement: No such requirement\nRefs: G1\n" <>
          "The server SHALL do it.\n"
      )
    end)
  end

  defp small_change(id, opts) do
    depends_on = Keyword.get(opts, :depends_on, [])
    op = Keyword.get(opts, :op, "ADDED")
    name = Keyword.get(opts, :name, "Base rule")
    text = Keyword.get(opts, :text, "The server SHALL keep the base rule.")

    %{
      "change.md" => """
      ---
      format: goodflows-change/2
      id: #{id}
      size: small
      door: two_way
      capabilities: [stored-changes]
      depends_on: [#{Enum.join(depends_on, ", ")}]
      goals: [{id: G1, text: A goal}]
      non_goals: []
      anti_goals: []
      decisions: []
      left_to_builder: [Everything else]
      ---

      ## Why

      Because.
      """,
      "specs/stored-changes/spec.md" => """
      ## #{op} Requirements

      ### Requirement: #{name}
      Refs: G1
      #{text}
      """,
      "qa-scenarios.md" => """
      ---
      format: qa-scenarios/2
      source: intent
      change: "#{id}"
      specs: uncommitted
      review: null
      scenarios:
        - id: 1
          name: "It works"
          priority: must
          covers:
            - capability: "stored-changes"
              requirement: "#{name}"
              implied: true
      ---

      ## Scenarios

      ### 1. It works (Must)

      Steps.
      """
    }
  end

  describe "scenario 3: a push stores its validation result" do
    test "valid and invalid pushes are both stored with their result", ctx do
      upload(ctx) |> json_response(201)

      good = push_files(ctx, "good-one", Fixture.change("good-one")) |> json_response(201)
      assert_schema(good, "StoredChangePushResponse", ApiSpec.spec())
      validation = good["data"]["validation"]

      assert %{
               "valid" => true,
               "errors" => [],
               "errors_total" => 0,
               "specs_commit" => "5b5e2a6"
             } = validation

      assert {:ok, _at, 0} = DateTime.from_iso8601(validation["validated_at"])

      assert Enum.any?(
               validation["warnings"],
               &(&1["path"] == nil and &1["message"] =~ "requirements is more than")
             )

      bad = push_files(ctx, "bad-one", bad_files()) |> json_response(201)
      assert bad["data"]["version"] == 1
      validation = bad["data"]["validation"]
      assert validation["valid"] == false

      assert Enum.any?(
               validation["errors"],
               &(&1["path"] == "specs/stored-changes/spec.md" and
                   &1["message"] =~ "No such requirement")
             )

      assert Enum.any?(
               validation["errors"],
               &(&1["path"] == "specs/stored-changes/spec.md" and &1["message"] =~ "Refs:")
             )

      shown = read(ctx, "bad-one")
      assert_schema(shown, "StoredChangeResponse", ApiSpec.spec())
      assert shown["data"]["validation"] == validation
    end

    test "a pending push stores its validation result at commit", ctx do
      upload(ctx) |> json_response(201)
      committed = store_artifact(ctx, "good-one", "shot bytes")
      validation = committed["data"]["validation"]
      assert %{"valid" => true, "specs_commit" => "5b5e2a6"} = validation
      assert read(ctx, "good-one")["data"]["validation"] == validation
    end
  end

  describe "scenario 4: the server agrees with goodflows 0.15.0" do
    test "each fixture copy's result, error files and warnings match 0.15.0's", ctx do
      upload(ctx) |> json_response(201)

      for {id, edit, valid, files} <- [
            {"fx-ok", :none, true, []},
            {"fx-uncovered", :uncovered, false, ["specs/stored-changes/spec.md"]},
            {"fx-uncited", :uncited, false, ["change.md"]},
            {"fx-cover", :cover, false, ["qa-scenarios.md"]},
            {"fx-nowhy", :nowhy, false, ["change.md"]}
          ] do
        validation = push_files(ctx, id, Fixture.change(id, edit)) |> json_response(201)
        validation = validation["data"]["validation"]
        assert validation["valid"] == valid, id
        assert error_files(validation) == files, "#{id}: #{inspect(validation["errors"])}"

        assert validation["warnings"] |> Enum.map(& &1["path"]) |> Enum.sort() ==
                 [nil, "specs/project-events/spec.md"],
               id
      end
    end
  end

  describe "scenario 5: without a snapshot" do
    test "only changes that read no spec validate", ctx do
      covering =
        small_change("no-delta", [])
        |> Map.delete("specs/stored-changes/spec.md")
        |> Map.update!(
          "change.md",
          &String.replace(&1, "capabilities: [stored-changes]", "capabilities: []")
        )
        |> Map.update!(
          "change.md",
          &String.replace(&1, "goals: [{id: G1, text: A goal}]", "goals: []")
        )

      first = push_files(ctx, "no-delta", covering) |> json_response(201)

      assert [%{"path" => nil, "message" => message}] = first["data"]["validation"]["errors"]
      assert message =~ "upload the project's specs"

      bare =
        Map.update!(
          covering,
          "qa-scenarios.md",
          &Regex.replace(~r/    covers:\n(      .*\n)+/, &1, "")
        )

      second = push_files(ctx, "no-delta", bare) |> json_response(201)
      assert second["data"]["validation"]["valid"] == true

      files =
        Fixture.change("with-delta")
        |> Map.update!(
          "specs/stored-changes/spec.md",
          &String.replace(&1, "Refs: D21\n", "", global: false)
        )

      delta = push_files(ctx, "with-delta", files) |> json_response(201)
      errors = delta["data"]["validation"]["errors"]
      assert Enum.count(errors, &(&1["path"] == nil)) == 1
      refute Enum.any?(errors, &(&1["message"] =~ "is not in goodflows/specs"))
      refute Enum.any?(errors, &(&1["message"] =~ "which neither this change"))
      assert Enum.any?(errors, &(&1["message"] =~ "has no Refs: line"))
    end
  end

  describe "scenario 6: dependencies resolve against stored changes" do
    test "stored, abandoned, cyclic, archived and unknown dependencies", ctx do
      upload(ctx) |> json_response(201)
      valid? = &(&1 |> json_response(201) |> get_in(["data", "validation", "valid"]))
      errors = &(&1 |> json_response(201) |> get_in(["data", "validation", "errors"]))

      assert valid?.(push_files(ctx, "dep-base", small_change("dep-base", [])))

      user = fn deps, text ->
        small_change("dep-user", depends_on: deps, op: "MODIFIED", text: text)
      end

      assert valid?.(push_files(ctx, "dep-user", user.(["dep-base"], "The rule SHALL change.")))

      missing =
        errors.(push_files(ctx, "dep-user", user.(["dep-missing"], "The rule SHALL change.")))

      assert Enum.any?(missing, &(&1["path"] == "change.md" and &1["message"] =~ "dep-missing"))

      assert %{
               "path" => "specs/stored-changes/spec.md",
               "message" =>
                 "MODIFIED requirement \"Base rule\" is not in " <>
                   "goodflows/specs/stored-changes/spec.md; active change dep-base adds this " <>
                   "requirement; add dep-base to depends_on"
             } in missing

      assert valid?.(push_files(ctx, "dep-user", user.(["dep-base"], "The rule SHALL change.")))
      ctx.sk_conn |> move(ctx, "dep-base", %{"to" => "abandoned"}) |> json_response(200)

      abandoned =
        errors.(push_files(ctx, "dep-user", user.(["dep-base"], "The rule SHALL change again.")))

      assert Enum.any?(abandoned, &(&1["message"] =~ "dep-base" and &1["message"] =~ "abandoned"))

      ctx.sk_conn |> move(ctx, "dep-base", %{"to" => "backlog"}) |> json_response(200)

      cycle =
        errors.(push_files(ctx, "dep-base", small_change("dep-base", depends_on: ["dep-user"])))

      assert Enum.any?(
               cycle,
               &(&1["message"] =~ "cycle: dep-base → dep-user → dep-base")
             )

      old = fn deps -> small_change("dep-old", depends_on: deps, name: "Old rule") end
      assert valid?.(push_files(ctx, "dep-old", old.(["add-stored-changes"])))
      nothing = errors.(push_files(ctx, "dep-old", old.(["add-nothing"])))
      assert Enum.any?(nothing, &(&1["message"] =~ "add-nothing"))
    end
  end

  describe "scenario 7: moves validate the latest version again" do
    test "the gates refuse invalid versions, store fresh results and leave withdrawal ungated",
         ctx do
      upload(ctx) |> json_response(201)
      first = push_files(ctx, "good-one", Fixture.change("good-one")) |> json_response(201)
      bad = push_files(ctx, "bad-one", bad_files()) |> json_response(201)
      before = {updated_at(ctx, "bad-one"), Repo.aggregate(Event, :count)}

      refused =
        ctx.sk_conn |> move(ctx, "bad-one", %{"to" => "ready_for_human"}) |> json_response(409)

      assert %{"error" => "change_invalid", "detail" => _, "validation" => validation} =
               refused["errors"]

      assert_schema(refused, "StoredChangeConflictResponse", ApiSpec.spec())
      assert validation["errors"] == bad["data"]["validation"]["errors"]
      assert read(ctx, "bad-one")["data"]["state"] == "backlog"
      # A refused gate stores the result but is not a work-field change.
      assert {updated_at(ctx, "bad-one"), Repo.aggregate(Event, :count)} == before

      ctx.sk_conn |> move(ctx, "good-one", %{"to" => "ready_for_human"}) |> json_response(200)
      moved = read(ctx, "good-one")["data"]["validation"]
      assert moved["validated_at"] > first["data"]["validation"]["validated_at"]

      upload(ctx, broken_specs(), "abcdef1") |> json_response(201)
      assert read(ctx, "good-one")["data"]["validation"] == moved
      before = {updated_at(ctx, "good-one"), Repo.aggregate(Event, :count)}

      refused =
        ctx.member_sk_conn
        |> move(ctx, "good-one", %{"to" => "ready_for_agent", "version" => 1})
        |> json_response(409)

      assert refused["errors"]["error"] == "change_invalid"
      assert Enum.any?(refused["errors"]["validation"]["errors"], &(&1["message"] =~ @dropped))
      shown = read(ctx, "good-one")["data"]
      assert shown["state"] == "ready_for_human"
      assert %{"valid" => false, "specs_commit" => "abcdef1"} = shown["validation"]
      assert {updated_at(ctx, "good-one"), Repo.aggregate(Event, :count)} == before

      upload(ctx) |> json_response(201)

      ctx.member_sk_conn
      |> move(ctx, "good-one", %{"to" => "ready_for_agent", "version" => 1})
      |> json_response(200)

      shown = read(ctx, "good-one")["data"]
      assert shown["approved_version"] == 1
      assert shown["validation"]["valid"] == true

      upload(ctx, broken_specs(), "abcdef1") |> json_response(201)

      # D35: retrying the approving move moves nothing and is not validated.
      ctx.member_sk_conn
      |> move(ctx, "good-one", %{"to" => "ready_for_agent", "version" => 1})
      |> json_response(200)

      assert read(ctx, "good-one")["data"]["validation"]["specs_commit"] == "5b5e2a6"

      ctx.sk_conn |> move(ctx, "good-one", %{"to" => "ready_for_human"}) |> json_response(200)
    end
  end

  # Supersedes arch-one's approval snapshot 100 days ago and returns its id.
  defp age_approval_snapshot(ctx) do
    %Change{approval_snapshot_id: id} =
      Repo.get_by!(Change, project_id: ctx.project.id, change_id: "arch-one")

    assert id
    long_ago = DateTime.add(DateTime.utc_now(), -100 * 86_400, :second)

    Repo.update_all(where(GoodFlows.SpecsSnapshots.Snapshot, id: ^id),
      set: [superseded_at: long_ago]
    )

    id
  end

  defp set_change(ctx, fields) do
    Repo.update_all(
      where(Change, project_id: ^ctx.project.id, change_id: "arch-one"),
      set: fields
    )
  end

  describe "the archive push gate" do
    @stamp "---\nformat: goodflows-verification/1\nchange: arch-one\n" <>
             "base: 0123456789abcdef0123456789abcdef01234567\ndeltas: {}\nfiles: {}\nopen: []\n---\n"

    setup ctx do
      upload(ctx) |> json_response(201)
      push_files(ctx, "arch-one", Fixture.change("arch-one")) |> json_response(201)

      ctx.member_sk_conn
      |> move(ctx, "arch-one", %{"to" => "ready_for_agent", "version" => 1})
      |> json_response(200)

      Repo.update_all(
        where(Change, project_id: ^ctx.project.id, change_id: "arch-one"),
        set: [state: "in_progress"]
      )

      :ok
    end

    test "passes against the approval snapshot after a later upload breaks the change", ctx do
      upload(ctx, broken_specs(), "abcdef1") |> json_response(201)
      files = Map.put(Fixture.change("arch-one"), "verification.md", @stamp)

      stored = push_files(ctx, "arch-one", files, %{"archive" => true}) |> json_response(201)
      assert stored["data"]["archived"]
      assert %{"valid" => true, "specs_commit" => "5b5e2a6"} = stored["data"]["validation"]
    end

    test "refuses a version invalid against both snapshots, storing nothing", ctx do
      files =
        Fixture.change("arch-one")
        |> Map.put("verification.md", @stamp)
        |> Map.update!("change.md", &String.replace(&1, "## Why", "## Why\n\nTBD", global: false))

      refused = push_files(ctx, "arch-one", files, %{"archive" => true}) |> json_response(409)
      assert refused["errors"]["error"] == "change_invalid"
      assert Enum.any?(refused["errors"]["validation"]["errors"], &(&1["message"] =~ "TBD"))
      assert latest(ctx, "arch-one") == 1
    end

    test "an archive push that fails an earlier check is refused with that check", ctx do
      files =
        Fixture.change("arch-one")
        |> Map.put("verification.md", @stamp)
        |> Map.update!("change.md", &String.replace(&1, "## Why", "## Why\n\nTBD", global: false))

      refused =
        ctx.sk_conn
        |> post_json(
          api(ctx, "/changes/arch-one/versions"),
          Map.put(Fixture.push_body(files, 0), "archive", true)
        )
        |> json_response(409)

      assert refused["errors"]["error"] == "version_conflict"
    end

    test "an invalid archive push whose artifacts are all stored is 409, storing nothing",
         ctx do
      store_artifact(ctx, "art-src", "stored shot")

      files =
        Fixture.change("arch-one")
        |> Map.put("verification.md", @stamp)
        |> Map.update!("change.md", &String.replace(&1, "## Why", "## Why\n\nTBD", global: false))

      body = %{"archive" => true, "artifacts" => [decl("stored shot")]}
      refused = push_files(ctx, "arch-one", files, body) |> json_response(409)
      assert refused["errors"]["error"] == "change_invalid"
      assert latest(ctx, "arch-one") == 1
    end

    test "a pending archive push a new snapshot makes invalid ends at commit with 409", ctx do
      # As for a change approved before validation: no approval snapshot to fall back on.
      Repo.update_all(where(Change, project_id: ^ctx.project.id, change_id: "arch-one"),
        set: [approval_snapshot_id: nil]
      )

      files = Map.put(Fixture.change("arch-one"), "verification.md", @stamp)
      body = %{"archive" => true, "artifacts" => [decl("new shot")]}
      pending = push_files(ctx, "arch-one", files, body) |> json_response(202)
      refute Map.has_key?(pending["data"], "validation")
      upload_artifact(pending, "new shot")
      upload(ctx, broken_specs(), "abcdef1") |> json_response(201)

      refused = commit(ctx, pending["data"]["push_id"]) |> json_response(409)
      assert refused["errors"]["error"] == "change_invalid"
      assert refused["errors"]["validation"]["specs_commit"] == "abcdef1"
      assert latest(ctx, "arch-one") == 1
      assert commit(ctx, pending["data"]["push_id"]) |> json_response(404)
    end

    test "a change with spec deltas is refused while the project has no specs (D38)", ctx do
      Repo.delete_all(where(GoodFlows.SpecsSnapshots.Snapshot, project_id: ^ctx.project.id))

      assert %Change{state: "in_progress", approved_version: 1, approval_snapshot_id: nil} =
               Repo.get_by!(Change, project_id: ctx.project.id, change_id: "arch-one")

      files = Map.put(Fixture.change("arch-one"), "verification.md", @stamp)
      refused = push_files(ctx, "arch-one", files, %{"archive" => true}) |> json_response(409)

      assert %{"error" => "change_invalid", "validation" => validation} = refused["errors"]
      assert %{"valid" => false, "specs_commit" => nil} = validation

      assert Enum.any?(
               validation["errors"],
               &(&1["message"] =~ "The project has no specs snapshot" and
                   &1["message"] =~ "PUT /api/v1/projects/:project/specs")
             )

      assert latest(ctx, "arch-one") == 1
      refute Repo.exists?(where(Version, archived: true))
    end

    test "the approval snapshot is kept past 90 days while the change is in progress", ctx do
      upload(ctx, broken_specs(), "abcdef1") |> json_response(201)
      id = age_approval_snapshot(ctx)

      GoodFlows.SpecsSnapshots.sweep()
      assert Repo.get(GoodFlows.SpecsSnapshots.Snapshot, id)

      set_change(ctx, state: "in_review")
      GoodFlows.SpecsSnapshots.sweep()
      assert Repo.get(GoodFlows.SpecsSnapshots.Snapshot, id)

      set_change(ctx, state: "ready_for_agent")
      GoodFlows.SpecsSnapshots.sweep()
      assert Repo.get(GoodFlows.SpecsSnapshots.Snapshot, id)
    end

    test "the approval snapshot is kept while the change is done and its latest version unarchived, deleted once archived",
         ctx do
      upload(ctx, broken_specs(), "abcdef1") |> json_response(201)
      id = age_approval_snapshot(ctx)

      set_change(ctx, state: "done")
      GoodFlows.SpecsSnapshots.sweep()
      assert Repo.get(GoodFlows.SpecsSnapshots.Snapshot, id)

      Repo.update_all(
        from(v in Version,
          join: c in Change,
          on: c.id == v.stored_change_id and c.latest_version == v.version,
          where: c.project_id == ^ctx.project.id and c.change_id == "arch-one"
        ),
        set: [archived: true]
      )

      GoodFlows.SpecsSnapshots.sweep()
      refute Repo.get(GoodFlows.SpecsSnapshots.Snapshot, id)
    end

    test "the approval snapshot is deleted past 90 days once the change is abandoned", ctx do
      upload(ctx, broken_specs(), "abcdef1") |> json_response(201)
      id = age_approval_snapshot(ctx)

      set_change(ctx, state: "abandoned")
      GoodFlows.SpecsSnapshots.sweep()
      refute Repo.get(GoodFlows.SpecsSnapshots.Snapshot, id)
    end

    test "the snapshot is deleted past 90 days when no approval stands on it", ctx do
      upload(ctx, broken_specs(), "abcdef1") |> json_response(201)
      id = age_approval_snapshot(ctx)

      set_change(ctx, approved_version: nil, approval_snapshot_id: nil)
      GoodFlows.SpecsSnapshots.sweep()
      refute Repo.get(GoodFlows.SpecsSnapshots.Snapshot, id)
    end
  end

  describe "scenario 8: validate files without storing them" do
    test "answers the result, stores nothing and records no event", ctx do
      upload(ctx) |> json_response(201)
      bad = push_files(ctx, "bad-one", bad_files()) |> json_response(201)
      events = Repo.aggregate(Event, :count)
      validate = api(ctx, "/changes/validate")

      result = ctx.sk_conn |> post_json(validate, %{"files" => bad_files()}) |> json_response(200)
      assert_schema(result, "StoredChangeValidationResponse", ApiSpec.spec())
      assert result["data"]["valid"] == false
      assert result["data"]["errors"] == bad["data"]["validation"]["errors"]
      assert latest(ctx, "bad-one") == 1
      assert Repo.aggregate(Event, :count) == events

      never =
        ctx.sk_conn
        |> post_json(validate, %{"files" => Fixture.change("never-made")})
        |> json_response(200)

      assert is_boolean(never["data"]["valid"])
      assert ctx.sk_conn |> get(api(ctx, "/changes/never-made")) |> json_response(404)

      notes =
        ctx.sk_conn
        |> post_json(validate, %{"files" => Map.put(bad_files(), "notes.txt", "x")})
        |> json_response(422)

      assert Map.has_key?(notes["errors"], "files.notes.txt")

      source =
        ctx.sk_conn
        |> post_json(validate, %{"files" => bad_files(), "source" => %{}})
        |> json_response(422)

      assert Map.has_key?(source["errors"], "source")

      create(ctx, "gone-one") |> json_response(201)
      ctx.sk_conn |> move(ctx, "gone-one", %{"to" => "abandoned"}) |> json_response(200)

      gone =
        ctx.sk_conn
        |> post_json(validate, %{"files" => Fixture.change("gone-one")})
        |> json_response(200)

      assert is_boolean(gone["data"]["valid"])

      assert ctx.pk_conn |> post_json(validate, %{"files" => bad_files()}) |> json_response(403)
    end

    test "a body that is not an object is 422, as on the push route", ctx do
      validate = api(ctx, "/changes/validate")

      for body <- ["[]", ~s("x"), "1", "null"] do
        refused = ctx.sk_conn |> post_json(validate, body) |> json_response(422)
        assert refused["errors"] == %{"body" => ["must be an object"]}, body
      end
    end
  end

  describe "scenario 9: list rows and versions carry validity" do
    test "valid on rows and version lists, the full validation on a version read", ctx do
      upload(ctx) |> json_response(201)
      push_files(ctx, "good-one", Fixture.change("good-one")) |> json_response(201)
      push_files(ctx, "bad-one", bad_files()) |> json_response(201)
      create(ctx, "empty-one") |> json_response(201)

      list = ctx.sk_conn |> get(api(ctx, "/changes")) |> json_response(200)
      assert_schema(list, "StoredChangeListResponse", ApiSpec.spec())
      valid = Map.new(list["data"], &{&1["change_id"], &1["valid"]})
      assert valid == %{"good-one" => true, "bad-one" => false, "empty-one" => nil}

      versions = ctx.sk_conn |> get(api(ctx, "/changes/bad-one/versions")) |> json_response(200)
      assert_schema(versions, "StoredChangeVersionListResponse", ApiSpec.spec())
      assert [%{"valid" => false}] = versions["data"]

      one = ctx.sk_conn |> get(api(ctx, "/changes/bad-one/versions/1")) |> json_response(200)
      assert_schema(one, "StoredChangeVersionResponse", ApiSpec.spec())
      assert %{"valid" => false, "errors_total" => n} = one["data"]["validation"]
      assert n > 0

      public = ctx.pk_conn |> get(api(ctx, "/changes/bad-one/versions")) |> json_response(200)
      assert [%{"valid" => false} = entry] = public["data"]
      refute Map.has_key?(entry, "validation")
    end

    test "a version stored before validation reads as not validated", ctx do
      push_files(ctx, "old-1", small_change("old-1", [])) |> json_response(201)

      Repo.update_all(Version, set: [validation: nil])
      Repo.update_all(Change, set: [valid: nil])

      assert read(ctx, "old-1")["data"]["validation"] == nil

      [row] = ctx.sk_conn |> get(api(ctx, "/changes")) |> json_response(200) |> Map.get("data")
      assert row["valid"] == nil

      ctx.sk_conn |> move(ctx, "old-1", %{"to" => "ready_for_human"}) |> json_response(409)
      assert read(ctx, "old-1")["data"]["validation"]["valid"] == false
    end
  end

  describe "scenario 10: uploads and pushes are recorded in the feed" do
    defp feed(ctx, type) do
      ctx.sk_conn
      |> get(api(ctx, "/events"))
      |> json_response(200)
      |> Map.fetch!("data")
      |> Enum.filter(&(&1["type"] == type))
    end

    test "specs_uploaded per changing upload, and change_pushed carries valid", ctx do
      owner = Repo.preload(ctx.sk_key, :account_user).account_user

      actor = %{
        "user_id" => owner.user_id,
        "key_id" => ctx.sk_key.id,
        "channel" => "cli"
      }

      upload(ctx) |> json_response(201)
      upload(ctx) |> json_response(200)
      upload(ctx, Fixture.specs(), "XYZ") |> json_response(422)

      ctx.pk_conn
      |> put_json(api(ctx, "/specs"), %{
        "commit" => "abcdef1",
        "files" => Fixture.specs(),
        "archived" => []
      })
      |> json_response(403)

      upload(ctx, broken_specs()) |> json_response(201)
      upload(ctx) |> json_response(201)

      files = map_size(Fixture.specs())

      assert [
               %{"number" => nil, "data" => first, "actor" => ^actor},
               %{"number" => nil, "data" => second, "actor" => ^actor},
               %{"number" => nil, "data" => third, "actor" => ^actor}
             ] = feed(ctx, "specs_uploaded")

      for data <- [first, second, third],
          do: assert(data == %{"commit" => "5b5e2a6", "files" => files})

      push_files(ctx, "good-one", Fixture.change("good-one")) |> json_response(201)
      push_files(ctx, "bad-one", bad_files()) |> json_response(201)
      push_files(ctx, "good-one", Fixture.change("good-one")) |> json_response(200)

      assert [
               %{
                 "number" => nil,
                 "actor" => ^actor,
                 "data" => %{
                   "change_id" => "good-one",
                   "version" => 1,
                   "archived" => false,
                   "valid" => true
                 }
               },
               %{
                 "number" => nil,
                 "actor" => ^actor,
                 "data" => %{
                   "change_id" => "bad-one",
                   "version" => 1,
                   "archived" => false,
                   "valid" => false
                 }
               }
             ] = feed(ctx, "change_pushed")
    end
  end

  test "scenario 11: OpenAPI describes the validate route, change_invalid and validation", %{
    conn: conn
  } do
    spec = conn |> get(~p"/api/v1/openapi") |> json_response(200)
    paths = spec["paths"]
    base = "/api/v1/projects/{project}/changes"

    validate = paths[base <> "/validate"]["post"]
    assert validate

    assert validate["responses"] |> Map.keys() |> Enum.sort() ==
             ~w(200 400 401 403 404 406 408 409 413 415 422 503)

    for {route, verb} <- [
          {base <> "/{change_id}/state", "post"},
          {base <> "/{change_id}/versions", "post"}
        ] do
      assert Map.has_key?(paths[route][verb]["responses"], "503"), route
    end

    schemas = spec["components"]["schemas"]

    assert "change_invalid" in schemas["StoredChangeConflictResponse"]["properties"]["errors"][
             "properties"
           ]["error"]["enum"]

    for name <- ~w(StoredChangePushResponse StoredChangeResponse StoredChangeVersionResponse) do
      assert "validation" in schemas[name]["properties"]["data"]["required"], name
    end

    assert "valid" in schemas["StoredChangeListResponse"]["properties"]["data"]["items"][
             "required"
           ]

    assert "valid" in schemas["StoredChangeVersionListResponse"]["properties"]["data"]["items"][
             "required"
           ]

    event = schemas["ProjectEvent"]
    types = event["properties"]["type"]["enum"]

    for type <- ~w(change_created change_pushed change_state_changed change_deleted
                   release_published deployment_status_changed specs_uploaded),
        do: assert(type in types, type)

    assert event["description"] =~ "`change_pushed`: `change_id`, `version`, `archived`, `valid`"
    assert event["description"] =~ "`specs_uploaded`: `commit`, `files`"
    assert event["description"] =~ "`release_published`: `version`, `commit`, `file_count`"
    assert event["description"] =~ "`deployment_status_changed`: `deployment_id`"
  end
end
