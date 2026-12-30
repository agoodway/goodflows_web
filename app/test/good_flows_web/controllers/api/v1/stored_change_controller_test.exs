defmodule GoodFlowsWeb.Api.V1.StoredChangeControllerTest do
  use GoodFlowsWeb.ConnCase, async: true

  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.SpryFixtures
  import GoodFlows.StoredChangeFixtures, only: [push_stored_change: 4, change_id: 1]
  import OpenApiSpex.TestAssertions

  alias GoodFlows.Repo
  alias GoodFlows.StoredChanges.{Change, Version}
  alias GoodFlowsWeb.ApiSpec

  setup :api_setup

  setup ctx, do: %{project: project_fixture(ctx.account)}

  @sha_a String.duplicate("a", 40)
  @sha_b String.duplicate("b", 40)
  @source %{"commit" => @sha_a, "branch" => "feat/login", "dirty" => false}

  defp changes_path(ctx, suffix \\ ""),
    do: "/api/v1/projects/#{ctx.project.slug}/changes#{suffix}"

  defp change_md(id, fields \\ %{}) do
    fields =
      Map.merge(
        %{"format" => "goodflows-change/2", "id" => id},
        fields
      )

    yaml =
      fields
      |> Enum.reject(fn {_key, value} -> value == :omit end)
      |> Enum.map_join("\n", fn {key, value} -> "#{key}: #{yaml_value(value)}" end)

    "---\n#{yaml}\n---\n\n## Why\n\nBecause.\n"
  end

  defp yaml_value(list) when is_list(list), do: "[" <> Enum.join(list, ", ") <> "]"
  defp yaml_value(value), do: value

  defp qa_md(change, extra \\ "") do
    """
    ---
    format: qa-scenarios/2
    source: intent
    change: "#{change}"
    specs: uncommitted
    review: null
    scenarios:
      - id: 1
        name: "Log in"
        priority: must
    #{extra}---

    # QA

    ### 1. Log in (Must)
    """
  end

  defp files(id \\ "add-login", fields \\ %{}) do
    %{
      "change.md" => change_md(id, fields),
      "qa-scenarios.md" => qa_md(id),
      "specs/login/spec.md" => "## ADDED Requirements\n\n### Requirement: Log in\nRefs: D1\n"
    }
  end

  # A change the server's validation accepts with no specs snapshot, for
  # tests that make a gated move or an archive push.
  defp valid_files(id \\ "add-login", body \\ "") do
    %{
      "change.md" => GoodFlows.StoredChangeFixtures.change_md(id) <> body,
      "qa-scenarios.md" => GoodFlows.StoredChangeFixtures.qa_md(id)
    }
  end

  # Creates the change when the project lacks it, then pushes against its
  # latest version; a change.md without a well-formed id goes to add-login.
  defp push_change(conn, ctx, files, source \\ @source) do
    body = %{"files" => files, "source" => source}
    push_stored_change(conn, ctx.project.slug, body, id: change_id(body) || "add-login")
  end

  defp versions_path(ctx), do: changes_path(ctx, "/add-login/versions")

  defp create_change!(ctx, id \\ "add-login"),
    do:
      ctx.sk_conn
      |> post_json(changes_path(ctx), %{"id" => id, "title" => id})
      |> json_response(201)

  defp versions_count, do: Repo.aggregate(Version, :count)

  def query_sent(_event, _measurements, _metadata, {test, id}),
    do: if(self() == test, do: send(test, {id, :query}))

  # Counts the Repo queries `fun` runs in this process.
  defp count_queries(fun) do
    id = {__MODULE__, make_ref()}
    test = self()

    :telemetry.attach(id, [:good_flows, :repo, :query], &__MODULE__.query_sent/4, {test, id})

    try do
      fun.()

      Stream.repeatedly(fn -> receive do: ({^id, :query} -> 1), after: (0 -> nil) end)
      |> Enum.take_while(& &1)
      |> length()
    after
      :telemetry.detach(id)
    end
  end

  defp events(ctx, type) do
    ctx.sk_conn
    |> get("/api/v1/projects/#{ctx.project.slug}/events")
    |> json_response(200)
    |> Map.fetch!("data")
    |> Enum.filter(&(&1["type"] == type))
  end

  describe "push" do
    test "the first push stores version 1 with its source and records an event", ctx do
      created = ctx.sk_conn |> push_change(ctx, files()) |> json_response(201)
      assert_schema(created, "StoredChangePushResponse", ApiSpec.spec())

      assert %{
               "change_id" => "add-login",
               "version" => 1,
               "state" => "backlog",
               "approved_version" => nil,
               "archived" => false,
               "replaced_version" => nil,
               "duplicate" => false,
               "source" => @source
             } = created["data"]

      owner = Repo.preload(ctx.sk_key, :account_user).account_user
      assert created["data"]["pushed_by"] == %{"user_id" => owner.user_id}

      assert [
               %{
                 "number" => nil,
                 "data" => %{"change_id" => "add-login", "version" => 1, "archived" => false}
               }
             ] = events(ctx, "change_pushed")

      changed = Map.put(files(), "change.md", change_md("add-login") <> "More.\n")
      nulls = %{"commit" => nil, "branch" => nil, "dirty" => true}

      assert %{"data" => %{"version" => 2, "replaced_version" => 1, "source" => ^nulls}} =
               ctx.sk_conn |> push_change(ctx, changed, nulls) |> json_response(201)

      stored = Repo.get_by!(Version, version: 2)
      assert {stored.commit, stored.branch, stored.dirty} == {nil, nil, true}
    end

    test "a second push names the replaced version and only it is latest", ctx do
      ctx.sk_conn |> push_change(ctx, files()) |> json_response(201)
      changed = Map.put(files(), "qa-scenarios.md", qa_md("add-login") <> "One more line.\n")

      assert %{"data" => %{"version" => 2, "replaced_version" => 1}} =
               ctx.sk_conn |> push_change(ctx, changed) |> json_response(201)

      list = ctx.sk_conn |> get(changes_path(ctx, "/add-login/versions")) |> json_response(200)
      assert_schema(list, "StoredChangeVersionListResponse", ApiSpec.spec())

      assert [%{"version" => 2, "latest" => true}, %{"version" => 1, "latest" => false}] =
               list["data"]
    end

    test "an identical push stores nothing and keeps the first source", ctx do
      ctx.sk_conn |> push_change(ctx, files()) |> json_response(201)
      other = %{@source | "commit" => @sha_b}

      duplicate = ctx.sk_conn |> push_change(ctx, files(), other) |> json_response(200)
      assert_schema(duplicate, "StoredChangePushResponse", ApiSpec.spec())

      assert %{
               "duplicate" => true,
               "version" => 1,
               "replaced_version" => 1,
               "source" => %{"commit" => @sha_a}
             } = duplicate["data"]

      assert versions_count() == 1
      assert length(events(ctx, "change_pushed")) == 1

      fewer = Map.delete(files(), "specs/login/spec.md")

      assert %{"data" => %{"version" => 2}} =
               ctx.sk_conn |> push_change(ctx, fewer) |> json_response(201)
    end

    test "a bad change.md or intent set is refused", ctx do
      assert %{"errors" => %{"files.change.md" => _}} =
               ctx.sk_conn
               |> push_change(ctx, Map.delete(files(), "change.md"))
               |> json_response(422)

      for {fields, field} <- [
            {%{"format" => "goodflows-change/1"}, "format"},
            {%{"status" => "proposed"}, "status"},
            {%{"id" => "Add_Login"}, "id"},
            {%{"id" => String.duplicate("a", 65)}, "id"},
            {%{"id" => "-login"}, "id"}
          ] do
        bad = Map.put(files(), "change.md", change_md("add-login", fields))

        errors =
          ctx.sk_conn |> push_change(ctx, bad) |> json_response(422) |> Map.fetch!("errors")

        assert Map.has_key?(errors, "files.change.md.#{field}"), inspect({field, errors})
      end

      not_yaml = Map.put(files(), "change.md", "# no front matter\n")

      assert %{"errors" => %{"files.change.md" => _}} =
               ctx.sk_conn |> push_change(ctx, not_yaml) |> json_response(422)

      other_change = Map.put(files(), "qa-scenarios.md", qa_md("add-logout"))

      assert %{"errors" => %{"files.qa-scenarios.md.change" => _}} =
               ctx.sk_conn |> push_change(ctx, other_change) |> json_response(422)

      diff_set =
        Map.put(
          files(),
          "qa-scenarios.md",
          String.replace(qa_md("add-login"), "source: intent", "source: diff")
        )

      assert %{"errors" => errors} =
               ctx.sk_conn |> push_change(ctx, diff_set) |> json_response(422)

      assert Enum.any?(Map.keys(errors), &String.starts_with?(&1, "files.qa-scenarios.md"))

      broken = Map.put(files(), "qa-scenarios.md", qa_md("add-login", "run: {}\n"))

      assert %{"errors" => %{"files.qa-scenarios.md" => _}} =
               ctx.sk_conn |> push_change(ctx, broken) |> json_response(422)

      assert Repo.aggregate(Change, :count) == 1
      assert versions_count() == 0
      assert events(ctx, "change_pushed") == []
    end

    test "a push failing only CLI validate rules is stored with its well-formed fields", ctx do
      fields = %{
        "size" => "huge",
        "door" => "one_way",
        "capabilities" => ["stored-changes", "review/answers"],
        "depends_on" => ["add-auth"]
      }

      body =
        files("add-login", fields)
        |> Map.put("specs/login/spec.md", "## ADDED Requirements\n\n### Requirement: No refs\n")

      assert %{
               "data" => %{
                 "size" => nil,
                 "door" => "one_way",
                 "capabilities" => ["stored-changes", "review/answers"],
                 "depends_on" => ["add-auth"]
               }
             } = ctx.sk_conn |> push_change(ctx, body) |> json_response(201)

      malformed = %{
        "size" => "small",
        "door" => "both",
        "capabilities" => ["ok", "Bad_Name"],
        "depends_on" => "add-auth"
      }

      assert %{
               "data" => %{
                 "size" => "small",
                 "door" => nil,
                 "capabilities" => nil,
                 "depends_on" => nil
               }
             } =
               ctx.sk_conn
               |> push_change(ctx, files("add-other", malformed))
               |> json_response(201)

      missing = files("add-third")

      assert %{"data" => %{"size" => nil, "door" => nil, "capabilities" => nil}} =
               ctx.sk_conn |> push_change(ctx, missing) |> json_response(201)
    end

    test "unknown paths are refused, naming them, and nested spec paths are stored", ctx do
      for path <- [
            "notes.txt",
            "specs/spec.md",
            "specs/Login/spec.md",
            "specs/login/other.md",
            "specs/-login/spec.md",
            "specs/login//spec.md",
            "../change.md",
            "specs/" <> String.duplicate("a", 510) <> "/spec.md"
          ] do
        errors =
          ctx.sk_conn
          |> push_change(ctx, Map.put(files(), path, "text"))
          |> json_response(422)
          |> Map.fetch!("errors")

        assert Enum.any?(errors, fn {key, messages} ->
                 String.starts_with?(key, "files.") and
                   String.contains?(key <> Enum.join(messages), String.slice(path, 0, 40))
               end),
               inspect({path, errors})
      end

      assert %{"errors" => %{"files.specs/login/spec.md" => [message]}} =
               ctx.sk_conn
               |> push_change(ctx, Map.put(files(), "specs/login/spec.md", "a\u0000b"))
               |> json_response(422)

      assert message =~ "U+0000"
      assert versions_count() == 0

      nested = Map.put(files(), "specs/review/answers/spec.md", "## Nested\n")
      ctx.sk_conn |> push_change(ctx, nested) |> json_response(201)

      shown = ctx.sk_conn |> get(changes_path(ctx, "/add-login")) |> json_response(200)

      assert %{"path" => "specs/review/answers/spec.md", "text" => "## Nested\n"} in shown[
               "data"
             ]["files"]
    end

    test "too many files or bytes are refused", ctx do
      many =
        Enum.reduce(1..101, files(), fn i, acc -> Map.put(acc, "specs/cap-#{i}/spec.md", "x") end)

      assert %{"errors" => %{"files" => [message]}} =
               ctx.sk_conn |> push_change(ctx, many) |> json_response(422)

      assert message =~ "100"

      base = %{"change.md" => change_md("add-login")}
      filler = 2_097_152 - byte_size(base["change.md"])
      text = String.duplicate("\"\\\n", div(filler, 3)) <> String.duplicate("x", rem(filler, 3))

      over = Map.put(base, "specs/big/spec.md", text <> "x")

      assert %{"errors" => %{"files" => [message]}} =
               ctx.sk_conn |> push_change(ctx, over) |> json_response(422)

      assert message =~ "2097152"
      assert versions_count() == 0

      exact = Map.put(base, "specs/big/spec.md", text)
      assert ctx.sk_conn |> push_change(ctx, exact) |> json_response(201)

      huge = ~s({"files": {"change.md": ") <> String.duplicate("x", 16 * 1024 * 1024) <> ~s("}})
      assert ctx.sk_conn |> post_json(versions_path(ctx), huge) |> json_response(413)
      assert versions_count() == 1
    end

    test "a body that is not JSON is 400, not application/json 415, too deep 422", ctx do
      create_change!(ctx)

      assert %{"errors" => %{"detail" => _}} =
               ctx.sk_conn |> post_json(versions_path(ctx), "{") |> json_response(400)

      body = Jason.encode!(%{"files" => files(), "source" => @source, "base_version" => 0})

      for type <- ["text/plain", "application/x-www-form-urlencoded"] do
        assert ctx.sk_conn
               |> put_req_header("content-type", type)
               |> post(versions_path(ctx), body)
               |> json_response(415),
               type
      end

      too_deep = String.duplicate("[", 9) <> String.duplicate("]", 9)

      assert ctx.sk_conn |> post_json(versions_path(ctx), too_deep) |> json_response(422) ==
               %{
                 "errors" => %{
                   "body" => [
                     "is nested deeper than the limit of 8 levels of objects and arrays; send a flatter document"
                   ]
                 }
               }

      assert versions_count() == 0
    end

    test "a malformed source or an extra key is refused", ctx do
      create_change!(ctx)

      for body <- [
            %{"files" => files()},
            %{"files" => files(), "source" => %{@source | "dirty" => "yes"}},
            %{"files" => files(), "source" => %{@source | "commit" => "xyz"}},
            %{"files" => files(), "source" => Map.put(@source, "remote", "origin")},
            %{
              "files" => files(),
              "source" => %{@source | "branch" => String.duplicate("b", 300)}
            },
            %{"files" => files(), "source" => %{@source | "branch" => ""}},
            %{"files" => files(), "source" => %{@source | "branch" => "a\tb"}},
            %{"files" => files(), "source" => %{@source | "branch" => "a\u007Fb"}},
            %{"files" => files(), "source" => %{@source | "branch" => "a\u0085b"}},
            %{"files" => files(), "source" => @source, "id" => "add-login"},
            %{"files" => files(), "source" => @source, "base_version" => -1},
            %{"files" => files(), "source" => @source, "base_version" => "0"},
            %{"files" => files(), "source" => @source, "archive" => "yes"},
            %{"files" => [], "source" => @source},
            %{"files" => %{"change.md" => 1}, "source" => @source}
          ] do
        body = Map.put_new(body, "base_version", 0)

        assert ctx.sk_conn |> post_json(versions_path(ctx), body) |> json_response(422),
               inspect(body)
      end

      assert versions_count() == 0
    end

    test "an archived change takes no further pushes", ctx do
      ctx.sk_conn |> push_change(ctx, valid_files()) |> json_response(201)

      Repo.update_all(Change, set: [state: "in_progress", approved_version: 1])

      archived =
        Map.put(
          valid_files(),
          "verification.md",
          GoodFlows.StoredChangeFixtures.verification_md("add-login")
        )

      assert %{"data" => %{"archived" => true, "version" => 2, "state" => "in_progress"}} =
               ctx.sk_conn
               |> push_stored_change(
                 ctx.project.slug,
                 %{
                   "files" => archived,
                   "source" => @source,
                   "archive" => true
                 },
                 []
               )
               |> json_response(201)

      Repo.update_all(Change, set: [state: "done"])
      refused = ctx.sk_conn |> push_change(ctx, files()) |> json_response(409)
      assert_schema(refused, "StoredChangeConflictResponse", ApiSpec.spec())
      assert %{"errors" => %{"error" => "change_archived", "detail" => detail}} = refused
      assert detail =~ "add-login"

      assert ctx.sk_conn
             |> push_change(ctx, Map.put(files(), "notes.txt", "x"))
             |> json_response(422)

      assert %{"data" => %{"duplicate" => true, "version" => 2}} =
               ctx.sk_conn
               |> push_stored_change(
                 ctx.project.slug,
                 %{
                   "files" => archived,
                   "source" => @source,
                   "archive" => true
                 },
                 []
               )
               |> json_response(200)

      assert versions_count() == 2
    end
  end

  describe "reads" do
    test "the list pages newest first and filters by state", ctx do
      for id <- ~w(a b c),
          do: ctx.sk_conn |> push_change(ctx, valid_files(id)) |> json_response(201)

      ctx.sk_conn
      |> post_json(changes_path(ctx, "/c/state"), %{"to" => "ready_for_human"})
      |> json_response(200)

      page = ctx.sk_conn |> get(changes_path(ctx, "?limit=2")) |> json_response(200)
      assert_schema(page, "StoredChangeListResponse", ApiSpec.spec())
      assert Enum.map(page["data"], & &1["change_id"]) == ["c", "b"]

      assert [%{"version" => 1, "state" => "ready_for_human", "last_pushed_at" => _} | _] =
               page["data"]

      assert is_binary(page["next_cursor"])

      rest =
        ctx.sk_conn
        |> get(changes_path(ctx, "?limit=2&cursor=#{page["next_cursor"]}"))
        |> json_response(200)

      assert Enum.map(rest["data"], & &1["change_id"]) == ["a"]
      assert rest["next_cursor"] == nil

      ready =
        ctx.sk_conn |> get(changes_path(ctx, "?state=ready_for_human")) |> json_response(200)

      assert Enum.map(ready["data"], & &1["change_id"]) == ["c"]

      for query <- [
            "?status=approved",
            "?state=approved",
            "?limit=0",
            "?limit=201",
            "?cursor=nope"
          ] do
        assert ctx.sk_conn |> get(changes_path(ctx, query)) |> json_response(422), query
      end
    end

    test "each listed change carries its linked change requests, for both key types", ctx do
      for id <- ~w(a b c), do: ctx.sk_conn |> push_change(ctx, files(id)) |> json_response(201)

      [a1, a2] =
        for branch <- ~w(feat/a1 feat/a2),
            do:
              create_cr_linked_before!(ctx.sk_conn, ctx.project, "a", %{
                "source_branch" => branch
              })

      b1 =
        create_cr_linked_before!(ctx.sk_conn, ctx.project, "b", %{"source_branch" => "feat/b"})

      ctx.sk_conn |> post_json(cr_path(ctx.project.slug, b1["number"], "/close"), %{})

      # Closing a1 after a2 exists rewrites a1's row after a2's, so the rows
      # are no longer stored in number order and only an ORDER BY keeps them.
      ctx.sk_conn |> post_json(cr_path(ctx.project.slug, a1["number"], "/close"), %{})

      # The same change id in another project of the account is not a link.
      other = project_fixture(ctx.account)
      create_cr(ctx.sk_conn, other.slug, %{"change_id" => "a", "source_branch" => "feat/other"})

      for conn <- [ctx.sk_conn, ctx.pk_conn] do
        page = conn |> get(changes_path(ctx)) |> json_response(200)
        assert_schema(page, "StoredChangeListResponse", ApiSpec.spec())

        assert Map.new(page["data"], &{&1["change_id"], &1["change_requests"]}) == %{
                 "a" => [
                   %{"number" => a1["number"], "state" => "closed"},
                   %{"number" => a2["number"], "state" => "draft"}
                 ],
                 "b" => [%{"number" => b1["number"], "state" => "closed"}],
                 "c" => []
               }
      end

      ctx.sk_conn |> get(changes_path(ctx)) |> json_response(200)
      one_row = count_queries(fn -> ctx.sk_conn |> get(changes_path(ctx, "?limit=1")) end)
      three_rows = count_queries(fn -> ctx.sk_conn |> get(changes_path(ctx, "?limit=3")) end)
      assert one_row == three_rows
    end

    test "the versions list pages newest first and refuses a bad limit or cursor", ctx do
      for text <- ~w(one two three) do
        changed = Map.put(files(), "change.md", change_md("add-login") <> text <> "\n")
        ctx.sk_conn |> push_change(ctx, changed) |> json_response(201)
      end

      path = changes_path(ctx, "/add-login/versions")
      page = ctx.sk_conn |> get(path <> "?limit=2") |> json_response(200)
      assert_schema(page, "StoredChangeVersionListResponse", ApiSpec.spec())
      assert Enum.map(page["data"], & &1["version"]) == [3, 2]
      assert is_binary(page["next_cursor"])

      rest =
        ctx.sk_conn |> get(path <> "?limit=2&cursor=#{page["next_cursor"]}") |> json_response(200)

      assert Enum.map(rest["data"], & &1["version"]) == [1]
      assert rest["next_cursor"] == nil

      for query <- ["?limit=0", "?limit=201", "?limit=x", "?cursor=nope"] do
        assert ctx.sk_conn |> get(path <> query) |> json_response(422), query
      end

      for conn <- [ctx.sk_conn, ctx.pk_conn] do
        assert %{"errors" => %{"detail" => detail}} =
                 conn |> get(changes_path(ctx, "/nope/versions")) |> json_response(404)

        assert detail =~ "No stored change nope in this project"
      end
    end

    test "a change is read with its files and linked change requests", ctx do
      cr = create_cr_linked_before!(ctx.sk_conn, ctx.project, "add-login")
      ctx.sk_conn |> push_change(ctx, files()) |> json_response(201)

      shown = ctx.sk_conn |> get(changes_path(ctx, "/add-login")) |> json_response(200)
      assert_schema(shown, "StoredChangeResponse", ApiSpec.spec())
      data = shown["data"]

      assert %{
               "change_id" => "add-login",
               "version" => 1,
               "state" => "backlog",
               "title" => "add-login",
               "approved_version" => nil,
               "approved" => false,
               "archived" => false
             } = data

      refute Map.has_key?(data, "status")
      assert data["change_requests"] == [%{"number" => cr["number"], "state" => "draft"}]

      assert Enum.sort_by(data["files"], & &1["path"]) ==
               files()
               |> Enum.map(fn {path, text} -> %{"path" => path, "text" => text} end)
               |> Enum.sort_by(& &1["path"])

      assert %{"errors" => %{"detail" => detail}} =
               ctx.sk_conn |> get(changes_path(ctx, "/unknown")) |> json_response(404)

      assert detail =~ "No stored change unknown in this project"
    end

    test "an older version is read with its own marks and the change's state", ctx do
      ctx.sk_conn |> push_change(ctx, valid_files()) |> json_response(201)

      ctx.sk_conn
      |> post_json(changes_path(ctx, "/add-login/state"), %{
        "to" => "ready_for_agent",
        "version" => 1
      })
      |> json_response(200)

      ctx.sk_conn |> push_change(ctx, valid_files("add-login", "Two.\n")) |> json_response(201)

      shown = ctx.sk_conn |> get(changes_path(ctx, "/add-login/versions/1")) |> json_response(200)
      assert_schema(shown, "StoredChangeVersionResponse", ApiSpec.spec())

      assert %{
               "version" => 1,
               "approved" => false,
               "archived" => false,
               "state" => "ready_for_human"
             } = shown["data"]

      assert %{
               "path" => "change.md",
               "text" => GoodFlows.StoredChangeFixtures.change_md("add-login")
             } in shown["data"]["files"]

      for {path, expected} <- [
            {"/add-login/versions/3", "add-login has no version 3"},
            {"/add-login/versions/x", "add-login has no version x"},
            {"/nope/versions/1", "No stored change nope in this project"}
          ] do
        assert %{"errors" => %{"detail" => detail}} =
                 ctx.sk_conn |> get(changes_path(ctx, path)) |> json_response(404)

        assert detail =~ expected, path
      end

      assert ctx.sk_conn |> get(changes_path(ctx, "/nope/versions")) |> json_response(404)
    end

    test "a public key lists without the pusher and cannot read file text", ctx do
      ctx.sk_conn |> push_change(ctx, files()) |> json_response(201)

      assert %{"data" => [%{"change_id" => "add-login"} = listed]} =
               ctx.pk_conn |> get(changes_path(ctx)) |> json_response(200)

      refute Map.has_key?(listed, "files")

      public = ctx.pk_conn |> get(changes_path(ctx, "/add-login/versions")) |> json_response(200)
      assert_schema(public, "StoredChangeVersionListResponse", ApiSpec.spec())
      assert [%{"pushed_by" => nil} = version] = public["data"]

      assert Enum.sort(Map.keys(version)) ==
               ~w(approved archived latest pushed_at pushed_by source valid version)

      assert %{"data" => [%{"pushed_by" => %{"user_id" => _}}]} =
               ctx.sk_conn |> get(changes_path(ctx, "/add-login/versions")) |> json_response(200)

      for path <- ["/add-login", "/add-login/versions/1", "/unknown", "/unknown/versions/1"] do
        assert %{"errors" => %{"detail" => detail}} =
                 ctx.pk_conn |> get(changes_path(ctx, path)) |> json_response(403),
               path

        assert detail =~ "Public (pk_) keys cannot read a stored change, one of its versions"
        assert detail =~ "use a private (sk_) key"
        refute detail =~ "unknown"
      end

      changed = Map.put(files(), "change.md", change_md("add-login") <> "x")
      assert ctx.pk_conn |> push_change(ctx, changed) |> json_response(403)
      assert ctx.pk_conn |> delete(changes_path(ctx, "/add-login")) |> json_response(403)
      assert ctx.other_conn |> get(changes_path(ctx)) |> json_response(404)
      assert ctx.member_sk_conn |> push_change(ctx, changed) |> json_response(201)
      assert versions_count() == 2
    end
  end

  describe "links" do
    @thread "https://ampcode.com/threads/T-1"
    @links ~s({tickets: [GOO-291], threads: ["#{@thread}"]})

    defp links_files(id, links), do: files(id, %{"links" => links})

    defp read(ctx, conn \\ nil, suffix),
      do: (conn || ctx.sk_conn) |> get(changes_path(ctx, suffix)) |> json_response(200)

    test "a pushed change's links are stored and returned by both reads (QA 1)", ctx do
      created =
        ctx.sk_conn |> push_change(ctx, links_files("try-links", @links)) |> json_response(201)

      assert created["data"]["version"] == 1
      refute Map.has_key?(created["data"], "links")

      expected = %{"tickets" => ["GOO-291"], "threads" => [@thread]}

      shown = read(ctx, "/try-links")
      assert_schema(shown, "StoredChangeResponse", ApiSpec.spec())
      assert shown["data"]["links"] == expected

      one = read(ctx, "/try-links/versions/1")
      assert_schema(one, "StoredChangeVersionResponse", ApiSpec.spec())
      assert one["data"]["links"] == expected

      duplicate =
        ctx.sk_conn |> push_change(ctx, links_files("try-links", @links)) |> json_response(200)

      assert duplicate["data"]["duplicate"]
      refute Map.has_key?(duplicate["data"], "links")

      ctx.sk_conn |> push_change(ctx, files("try-links")) |> json_response(201)

      latest = read(ctx, "/try-links")
      assert latest["data"]["version"] == 2
      assert Map.has_key?(latest["data"], "links")
      assert latest["data"]["links"] == nil
      assert read(ctx, "/try-links/versions/2")["data"]["links"] == nil
      assert read(ctx, "/try-links/versions/1")["data"]["links"] == expected
    end

    test "a key not given in change.md is absent from links, not null", ctx do
      ctx.sk_conn
      |> push_change(ctx, links_files("tickets-only", "{tickets: [GOO-7, goo-8]}"))
      |> json_response(201)

      assert read(ctx, "/tickets-only")["data"]["links"] == %{"tickets" => ["GOO-7", "goo-8"]}
    end

    test "one bad entry stores null links without refusing the push (QA 2)", ctx do
      good =
        ctx.sk_conn |> push_change(ctx, links_files("try-links", @links)) |> json_response(201)

      bad_links = ~s({tickets: [GOO-1, "GOO,2"], threads: ["#{@thread}"]})

      bad =
        ctx.sk_conn |> push_change(ctx, links_files("bad-links", bad_links)) |> json_response(201)

      refute Map.has_key?(bad["data"], "links")
      assert bad["data"] |> Map.keys() |> Enum.sort() == good["data"] |> Map.keys() |> Enum.sort()

      shown = read(ctx, "/bad-links")
      assert Map.has_key?(shown["data"], "links")
      assert shown["data"]["links"] == nil
      assert read(ctx, "/bad-links/versions/1")["data"]["links"] == nil

      malformed = [
        {"bad-url", ~s({threads: ["http://ampcode.com/threads/T-1"]})},
        {"empty-links", "{}"},
        {"pages-key", ~s({tickets: [GOO-1], pages: ["#{@thread}"]})},
        {"not-normalized", ~s({threads: ["https://AmpCode.com/threads/T-1"]})},
        {"repeated-ticket", "{tickets: [GOO-1, goo-1]}"},
        {"repeated-thread", ~s({threads: ["#{@thread}", "#{@thread}"]})},
        {"empty-tickets", "{tickets: []}"},
        {"long-ticket", "{tickets: [#{String.duplicate("a", 65)}]}"},
        {"too-many", "{tickets: [#{Enum.map_join(1..33, ", ", &"T-#{&1}")}]}"},
        {"null-threads", "{threads: null}"},
        {"a-string", "GOO-1"},
        {"a-list", "[GOO-1]"},
        {"null-links", "null"}
      ]

      for {id, links} <- malformed do
        pushed = ctx.sk_conn |> push_change(ctx, links_files(id, links)) |> json_response(201)
        refute Map.has_key?(pushed["data"], "links"), id
        assert read(ctx, "/#{id}")["data"]["links"] == nil, id
      end

      ctx.sk_conn
      |> push_change(
        ctx,
        links_files("max-links", "{tickets: [#{Enum.map_join(1..32, ", ", &"T-#{&1}")}]}")
      )
      |> json_response(201)

      assert length(read(ctx, "/max-links")["data"]["links"]["tickets"]) == 32
    end

    test "lists leave links out (QA 3)", ctx do
      ctx.sk_conn |> push_change(ctx, links_files("try-links", @links)) |> json_response(201)
      ctx.sk_conn |> push_change(ctx, files("try-links")) |> json_response(201)

      for conn <- [ctx.sk_conn, ctx.pk_conn] do
        rows = read(ctx, conn, "")["data"] ++ read(ctx, conn, "/try-links/versions")["data"]
        assert length(rows) == 3
        for row <- rows, do: refute(Map.has_key?(row, "links"))
      end
    end

    test "a version stored before links were read has none (QA 4)", ctx do
      ctx.sk_conn |> push_change(ctx, links_files("old-links", @links)) |> json_response(201)

      # A version stored before the links column existed reads it as NULL.
      Repo.update_all(Version, set: [links: nil])

      shown = read(ctx, "/old-links")
      assert shown["data"]["links"] == nil
      assert read(ctx, "/old-links/versions/1")["data"]["links"] == nil

      change_md = Enum.find(shown["data"]["files"], &(&1["path"] == "change.md"))["text"]
      assert change_md =~ "links: #{@links}"
    end
  end

  describe "delete" do
    test "is refused while a change request links the change", ctx do
      ctx.sk_conn |> push_change(ctx, files()) |> json_response(201)
      cr = create_cr_linked_before!(ctx.sk_conn, ctx.project, "add-login")
      ctx.sk_conn |> post_json(cr_path(ctx.project.slug, cr["number"], "/close"), %{})

      refused = ctx.sk_conn |> delete(changes_path(ctx, "/add-login")) |> json_response(409)
      assert_schema(refused, "StoredChangeLinkedResponse", ApiSpec.spec())

      assert refused["errors"]["change_requests"] == [
               %{"number" => cr["number"], "state" => "closed"}
             ]

      assert refused["errors"]["detail"] =~ "#{cr["number"]}"
      assert ctx.sk_conn |> get(changes_path(ctx, "/add-login/versions/1")) |> json_response(200)
      assert events(ctx, "change_deleted") == []
    end

    test "removes every version and the id starts over", ctx do
      ctx.sk_conn |> push_change(ctx, files("add-logout")) |> json_response(201)
      changed = Map.put(files("add-logout"), "verification.md", "# Verified\n")
      ctx.sk_conn |> push_change(ctx, changed) |> json_response(201)

      assert ctx.sk_conn |> delete(changes_path(ctx, "/add-logout")) |> response(204) == ""

      assert %{"errors" => %{"detail" => detail}} =
               ctx.sk_conn |> delete(changes_path(ctx, "/add-logout")) |> json_response(404)

      assert detail =~ "No stored change add-logout in this project"
      assert ctx.sk_conn |> get(changes_path(ctx, "/add-logout")) |> json_response(404)
      assert ctx.sk_conn |> get(changes_path(ctx, "/add-logout/versions/1")) |> json_response(404)
      assert versions_count() == 0

      assert [%{"number" => nil, "data" => %{"change_id" => "add-logout"}}] =
               events(ctx, "change_deleted")

      assert %{"data" => %{"version" => 1, "replaced_version" => nil}} =
               ctx.sk_conn |> push_change(ctx, files("add-logout")) |> json_response(201)
    end

    test "stored changes block project deletion", ctx do
      ctx.sk_conn |> push_change(ctx, files()) |> json_response(201)
      project_path = "/api/v1/projects/#{ctx.project.slug}"

      assert %{"errors" => %{"detail" => detail}} =
               ctx.sk_conn |> delete(project_path) |> json_response(409)

      assert detail =~ "stored changes"
      assert detail =~ "archived version cannot be deleted"
      assert ctx.sk_conn |> get(changes_path(ctx, "/add-login")) |> json_response(200)

      ctx.sk_conn |> delete(changes_path(ctx, "/add-login")) |> response(204)
      assert ctx.sk_conn |> delete(project_path) |> response(204)
    end
  end

  test "OpenAPI describes every stored-change route", %{conn: conn} do
    paths = conn |> get(~p"/api/v1/openapi") |> json_response(200) |> Map.fetch!("paths")
    base = "/api/v1/projects/{project}/changes"

    for {path, verb, params, statuses} <- [
          {base, "post", ~w(project), ~w(201 400 401 403 404 406 408 409 413 415 422)},
          {base <> "/{change_id}/versions", "post", ~w(project change_id),
           ~w(200 201 202 400 401 403 404 406 408 409 413 415 422 503 507)},
          {base <> "/{change_id}/state", "post", ~w(project change_id),
           ~w(200 400 401 403 404 406 408 409 413 415 422)},
          {base <> "/{change_id}/transitions", "get", ~w(project change_id limit cursor),
           ~w(200 401 403 404 422)},
          {base, "get", ~w(project limit cursor state assignee tag priority sort),
           ~w(200 401 403 404 422)},
          {base <> "/{change_id}", "patch", ~w(project change_id),
           ~w(200 400 401 403 404 406 408 413 415 422)},
          {base <> "/{change_id}", "get", ~w(project change_id), ~w(200 401 403 404)},
          {base <> "/{change_id}", "delete", ~w(project change_id), ~w(204 401 403 404 409)},
          {base <> "/{change_id}/versions", "get", ~w(project change_id limit cursor),
           ~w(200 401 403 404 422)},
          {base <> "/{change_id}/versions/{n}", "get", ~w(project change_id n),
           ~w(200 401 403 404)}
        ] do
      op = paths[path][verb]
      assert op, "#{verb} #{path}"
      names = Enum.map(op["parameters"], & &1["name"])
      assert Enum.sort(names) == Enum.sort(params), "#{verb} #{path}"

      for status <- statuses,
          do: assert(Map.has_key?(op["responses"], status), "#{verb} #{path} #{status}")

      if verb in ~w(post patch), do: assert(op["requestBody"]["required"])
    end

    for path <- [base, base <> "/{change_id}/versions", base <> "/{change_id}/state"] do
      assert %{"$ref" => ref} =
               paths[path]["post"]["responses"]["409"]["content"]["application/json"]["schema"]

      assert ref =~ "StoredChangeConflictResponse"
    end

    delete_op = paths[base <> "/{change_id}"]["delete"]

    assert %{"$ref" => ref} =
             delete_op["responses"]["409"]["content"]["application/json"]["schema"]

    assert ref =~ "StoredChangeDeleteConflictResponse"
    assert delete_op["description"] =~ "`change_archived`"

    schemas =
      conn |> get(~p"/api/v1/openapi") |> json_response(200) |> get_in(~w(components schemas))

    assert [%{"$ref" => linked}, %{"$ref" => archived}] =
             schemas["StoredChangeDeleteConflictResponse"]["oneOf"]

    assert linked =~ "StoredChangeLinkedResponse"
    assert archived =~ "StoredChangeArchivedDeleteResponse"

    assert schemas["StoredChangeArchivedDeleteResponse"]["properties"]["errors"]["required"] ==
             ~w(error archived_version detail)
  end

  test "OpenAPI states the move and archive rules change requests drive", %{conn: conn} do
    doc = conn |> get(~p"/api/v1/openapi") |> json_response(200)
    base = "/api/v1/projects/{project}/changes/{change_id}"
    flat = &String.replace(&1, ~r/\s+/, " ")
    move = doc["paths"][base <> "/state"]["post"]
    move_text = flat.(move["description"])
    push_text = flat.(doc["paths"][base <> "/versions"]["post"]["description"])
    schemas = doc["components"]["schemas"]

    assert move_text =~ "`ready_for_agent` to `in_progress` (the start move)"
    assert move_text =~ "`in_progress` or `in_review` to `abandoned`"
    assert move_text =~ "(including `in_review` to `in_review`)"
    assert move_text =~ "`state_derived` and `transition_not_allowed`; the `200`"
    assert move_text =~ "records nothing; `change_request_active`; `403`"
    refute move_text =~ "including any into or out of"

    for code <- ~w(transition_not_allowed state_derived change_request_active version_conflict),
        do: assert(move["responses"]["409"]["description"] =~ code)

    assert push_text =~ "and in `done` while its latest version is not archived"
    assert push_text =~ "before `done`, an archived version refuses no push"
    refute push_text =~ "only in `in_progress` or `in_review`"

    assert flat.(schemas["StoredChangePushRequest"]["description"]) =~
             "or in `done` while the latest version is not archived"

    assert flat.(schemas["StoredChangeConflictResponse"]["description"]) =~
             "`change_archived`: the change is `done` and its latest version is archived"
  end
end
