defmodule GoodFlowsWeb.AccountDashboardRoutingTest do
  use GoodFlowsWeb.ConnCase, async: true

  import GoodFlows.AccountsFixtures
  import GoodFlows.ChangeRequestFixtures, only: [sha: 1]
  import GoodFlows.GradingFixtures
  import GoodFlows.SpryFixtures
  import Phoenix.LiveViewTest

  alias GoodFlows.Accounts.Account
  alias GoodFlows.Accounts.AccountUser
  alias GoodFlows.Accounts.Scope
  alias GoodFlows.Caches.ObjectStore.Fake
  alias GoodFlows.ChangeRequests
  alias GoodFlows.Repo
  alias GoodFlows.ScenarioSets
  alias GoodFlows.VerifyRuns
  alias GoodFlows.WorkflowRuns
  alias GoodFlowsWeb.UserAuth
  alias Phoenix.LiveView

  @failed_flash "Unable to access this account."

  setup do
    n = System.unique_integer([:positive])
    user = user_without_accounts_fixture()

    acme = account_fixture(%{name: "Acme #{n}", slug: "acme-#{n}"})
    beta = account_fixture(%{name: "Beta #{n}", slug: "beta-#{n}"})
    other = account_fixture(%{name: "Other #{n}", slug: "other-#{n}"})
    paused = account_fixture(%{name: "Paused #{n}", slug: "paused-#{n}"})

    account_user_fixture(acme, user, :member)
    account_user_fixture(beta, user, :member)
    account_user_fixture(paused, user, :member)
    paused |> Ecto.Changeset.change(status: :suspended) |> Repo.update!()

    owner = account_user_fixture(acme, user_fixture(), :owner)
    {key, _token} = api_key_fixture(owner, %{type: :private})
    project = project_fixture(acme, %{slug: "web"})

    %{
      conn: log_in_user(build_conn(), user),
      user: user,
      acme: acme,
      beta: beta,
      other: other,
      paused: paused,
      key: key,
      project: project
    }
  end

  defp failed_access(conn) do
    {conn.status, get_resp_header(conn, "location"),
     Phoenix.Flash.get(conn.assigns.flash, :error), conn.resp_body}
  end

  describe "account dashboard URLs name the account by slug" do
    test "a member opens the account's pages by slug", ctx do
      base = "/dashboard/accounts/#{ctx.acme.slug}"

      {:ok, view, _html} = live(ctx.conn, base)
      assert has_element?(view, "#dashboard h1", ctx.acme.name)

      {:ok, view, _html} = live(ctx.conn, base <> "/projects")
      assert has_element?(view, "a[href='#{base}/projects/web']")

      {:ok, _view, html} = live(ctx.conn, base <> "/projects/web")
      assert html =~ "web"
    end

    test "the account's UUID in place of the slug is a failed lookup", ctx do
      conn = get(ctx.conn, "/dashboard/accounts/#{ctx.acme.id}/projects/web/changes/add-export")

      assert redirected_to(conn) == "/dashboard"
      assert Phoenix.Flash.get(conn.assigns.flash, :error) == @failed_flash
    end

    test "a slug shaped like a UUID opens its account", ctx do
      slug = Ecto.UUID.generate()
      shaped = account_fixture(%{name: "Shaped", slug: slug})
      account_user_fixture(shaped, ctx.user, :member)

      {:ok, view, _html} = live(ctx.conn, "/dashboard/accounts/#{slug}")
      assert has_element?(view, "#dashboard h1", "Shaped")
    end
  end

  describe "an unusable account segment gets one answer" do
    test "unknown, other, suspended, UUID, malformed and wrong-case segments look the same",
         ctx do
      baseline = failed_access(get(ctx.conn, "/dashboard/accounts/no-such-account"))
      assert {302, ["/dashboard"], @failed_flash, _body} = baseline

      segments = [
        ctx.other.slug,
        ctx.paused.slug,
        ctx.acme.id,
        "%20bad%20",
        "%00",
        "%FF",
        String.upcase(ctx.acme.slug),
        String.capitalize(ctx.acme.slug)
      ]

      for segment <- segments, suffix <- ["", "/projects"] do
        path = "/dashboard/accounts/#{segment}#{suffix}"
        assert failed_access(get(ctx.conn, path)) == baseline, "#{path} answered differently"
      end

      assert failed_access(get(ctx.conn, "/dashboard/accounts/no-such-account/projects")) ==
               baseline
    end

    test "the LiveView mount gives the same answer for every unusable segment", ctx do
      scope = Scope.for_user(ctx.user)

      mount = fn segment ->
        socket = %LiveView.Socket{
          endpoint: GoodFlowsWeb.Endpoint,
          assigns: %{__changed__: %{}, flash: %{}, current_scope: scope}
        }

        UserAuth.on_mount(:load_account_context, %{"account_slug" => segment}, %{}, socket)
      end

      assert {:cont, socket} = mount.(ctx.acme.slug)
      assert socket.assigns.current_account.id == ctx.acme.id

      segments = [
        "no-such-account",
        ctx.other.slug,
        ctx.paused.slug,
        ctx.acme.id,
        " bad ",
        <<0>>,
        <<0xFF>>,
        "acme\u0000x",
        String.upcase(ctx.acme.slug),
        String.capitalize(ctx.acme.slug)
      ]

      for segment <- segments do
        assert {:halt, socket} = mount.(segment), "#{inspect(segment)} was accepted"
        assert socket.redirected == {:redirect, %{status: 302, to: "/dashboard"}}
        assert Phoenix.Flash.get(socket.assigns.flash, :error) == @failed_flash
        refute Map.has_key?(socket.assigns, :current_account)
      end
    end
  end

  describe "a renamed account's old slug" do
    setup ctx do
      {:ok, renamed} = GoodFlows.Accounts.rename_account(ctx.acme, ctx.acme.slug <> "-new")
      %{renamed: renamed}
    end

    test "redirects a member to the same page and query", ctx do
      rest = "/projects/web/changes?state=a%20b&x=1"
      conn = get(ctx.conn, "/dashboard/accounts/#{ctx.acme.slug}#{rest}")
      assert redirected_to(conn) == "/dashboard/accounts/#{ctx.renamed.slug}#{rest}"
    end

    test "answers a non-member as if the account did not exist", ctx do
      conn = log_in_user(build_conn(), user_fixture())
      baseline = failed_access(get(conn, "/dashboard/accounts/no-such-account"))
      assert failed_access(get(conn, "/dashboard/accounts/#{ctx.acme.slug}")) == baseline
    end

    test "still mounts a page that was open during the rename", ctx do
      socket = %LiveView.Socket{
        endpoint: GoodFlowsWeb.Endpoint,
        assigns: %{__changed__: %{}, flash: %{}, current_scope: Scope.for_user(ctx.user)}
      }

      params = %{"account_slug" => ctx.acme.slug}
      assert {:cont, socket} = UserAuth.on_mount(:load_account_context, params, %{}, socket)
      assert socket.assigns.current_account.slug == ctx.renamed.slug
    end
  end

  describe "/dashboard opens the default account by slug" do
    test "lands on the last account opened", ctx do
      conn = get(ctx.conn, "/dashboard/accounts/#{ctx.beta.slug}")
      conn = conn |> recycle() |> get(~p"/dashboard")

      assert redirected_to(conn) == "/dashboard/accounts/#{ctx.beta.slug}"
    end

    test "lands on the first account by name in a fresh session" do
      n = System.unique_integer([:positive])
      user = user_without_accounts_fixture()
      earlier = DateTime.add(DateTime.utc_now(:second), -86_400)

      zulu =
        Repo.insert!(%Account{name: "Zulu #{n}", slug: "zulu-#{n}", inserted_at: earlier})

      Repo.insert!(%AccountUser{account_id: zulu.id, user_id: user.id, inserted_at: earlier})

      mike = account_fixture(%{name: "Mike #{n}", slug: "mike-#{n}"})
      account_user_fixture(mike, user, :member)

      conn = get(log_in_user(build_conn(), user), ~p"/dashboard")
      assert redirected_to(conn) == "/dashboard/accounts/#{mike.slug}"
    end

    test "a session that remembered an account by id still lands on it", ctx do
      conn =
        ctx.conn
        |> Plug.Conn.put_session(:last_account_id, ctx.beta.id)
        |> get(~p"/dashboard")

      assert redirected_to(conn) == "/dashboard/accounts/#{ctx.beta.slug}"
    end
  end

  describe "verify-run artifact download" do
    setup ctx do
      GoodFlows.StoredChangeFixtures.approved_change!(ctx.project, ctx.key, "add-export")

      {:ok, cr} =
        ChangeRequests.create(ctx.acme, ctx.project, ctx.key, %{
          "title" => "Export",
          "source_branch" => "feat/export",
          "change_id" => "add-export"
        })

      {:ok, :created, set} =
        ScenarioSets.upload(cr, ctx.key, set_body(intent_fm("add-export", [scenario("S1")])))

      shot = :crypto.strong_rand_bytes(2_000)

      doc =
        run_doc(set.digest, "intent", sha(1), [result("S1", "failed", ["shot-3"])],
          artifacts: [artifact("shot-3", shot)]
        )

      {:ok, %{run: run, uploads: [upload]}} =
        VerifyRuns.ingest(ctx.acme, ctx.project, ctx.key, doc)

      :ok = Fake.put(upload.upload_url, upload.upload_headers, shot)
      {:ok, run} = VerifyRuns.commit(ctx.project, ctx.key, run.run_id)

      %{run: run}
    end

    test "downloads by slug URL and refuses the UUID URL", ctx do
      path = fn segment ->
        "/dashboard/accounts/#{segment}/projects/web/verify-runs/#{ctx.run.run_id}/artifacts/shot-3"
      end

      conn = get(ctx.conn, path.(ctx.acme.slug))
      assert redirected_to(conn, 302) =~ "X-Amz-Signature"

      conn = get(ctx.conn, path.(ctx.acme.id))
      assert redirected_to(conn) == "/dashboard"
      assert Phoenix.Flash.get(conn.assigns.flash, :error) == @failed_flash
    end
  end

  describe "links to account pages carry the slug" do
    setup ctx do
      GoodFlows.StoredChangeFixtures.approved_change!(ctx.project, ctx.key, "add-export")

      {:ok, cr} =
        ChangeRequests.create(ctx.acme, ctx.project, ctx.key, %{
          "title" => "Export",
          "source_branch" => "feat/export",
          "change_id" => "add-export"
        })

      {:ok, ack} =
        WorkflowRuns.ingest(ctx.acme, ctx.project, nil, GoodFlows.WorkflowRunFixtures.minimal())

      %{cr: cr, run_id: ack.run_id}
    end

    test "every dashboard link and the account switcher carry the slug, never the id", ctx do
      base = "/dashboard/accounts/#{ctx.acme.slug}"
      project = base <> "/projects/web"

      pages = [
        base,
        base <> "/projects",
        base <> "/api-keys",
        project,
        project <> "/runs",
        project <> "/runs/#{ctx.run_id}",
        project <> "/change-requests",
        project <> "/change-requests/#{ctx.cr.number}",
        project <> "/review-policy",
        project <> "/changes",
        project <> "/changes/add-export"
      ]

      links =
        Enum.flat_map(pages, fn page ->
          {:ok, _view, html} = live(ctx.conn, page)

          ~r/(?:href|src)="([^"]*)"/
          |> Regex.scan(html, capture: :all_but_first)
          |> List.flatten()
          |> Enum.filter(&String.starts_with?(&1, "/dashboard/accounts/"))
        end)

      switcher = "/dashboard/accounts/#{ctx.beta.slug}"
      assert switcher in links
      assert "#{project}/changes/add-export" in links

      for link <- links do
        assert link == switcher or link == base or
                 String.starts_with?(link, base <> "/") or
                 String.starts_with?(link, base <> "?"),
               "#{link} does not carry the slug"

        refute link =~ ctx.acme.id
        refute link =~ ctx.beta.id
      end

      conn = get(ctx.conn, switcher)
      assert html_response(conn, 200) =~ ctx.beta.name
    end

    test "no dashboard path in the app's source is built from an account id" do
      # The interpolation that fills a dashboard path's account segment.
      account_segment = Regex.compile!("/dashboard/accounts/\\\\?#\\{([^}]*)\\}")

      offenders =
        Path.wildcard(Path.expand("../../lib/good_flows_web/**/*.{ex,heex}", __DIR__))
        |> Enum.flat_map(fn file ->
          file
          |> File.read!()
          |> then(&Regex.scan(account_segment, &1))
          |> Enum.map(fn [_, expr] -> {Path.relative_to_cwd(file), expr} end)
        end)
        |> Enum.reject(fn {_file, expr} -> String.ends_with?(expr, ".slug") end)

      assert offenders == []
    end
  end
end
