defmodule GoodFlowsWeb.OauthTest do
  use GoodFlows.MCPCase, async: false

  import Ecto.Query
  import Phoenix.LiveViewTest

  alias Boruta.Ecto.ScopeStore
  alias Boruta.Oauth.Scope
  alias GoodFlows.Oauth
  alias GoodFlows.Oauth.Consent
  alias GoodFlows.Oauth.MetadataCache
  alias GoodFlowsWeb.ConnCase
  alias GoodFlowsWeb.Oauth.ConsentChoice

  setup do
    user = user_fixture()
    account = account_fixture()
    account_user_fixture(account, user, :owner)
    %{user: user, account: account}
  end

  defp authorize_params(account, overrides \\ %{}) do
    {_verifier, challenge} = pkce_pair()

    Map.merge(
      %{
        "response_type" => "code",
        "client_id" => Oauth.client_id(),
        "redirect_uri" => Oauth.redirect_uri(),
        "code_challenge" => challenge,
        "code_challenge_method" => "S256",
        "scope" => "mcp:read",
        "resource" => Oauth.account_mcp_url(account.slug)
      },
      overrides
    )
  end

  defp authorize(user, params) do
    build_conn() |> ConnCase.log_in_user(user) |> get("/oauth/authorize", params)
  end

  defp register(body) do
    build_conn()
    |> put_req_header("content-type", "application/json")
    |> post("/oauth/register", Jason.encode!(body))
  end

  describe "discovery" do
    test "protected-resource metadata names the account's MCP URL and this issuer", %{
      account: account
    } do
      metadata =
        build_conn()
        |> get("/.well-known/oauth-protected-resource/accounts/#{account.slug}/mcp")
        |> json_response(200)

      assert metadata["resource"] == Oauth.account_mcp_url(account.slug)
      assert metadata["authorization_servers"] == [Oauth.issuer()]

      assert metadata["scopes_supported"] ==
               ["mcp:read", "mcp:write", "mcp:decide", "mcp:policy", "mcp:webhooks"]
    end

    test "protected-resource metadata is a 404 for an unknown account" do
      conn = get(build_conn(), "/.well-known/oauth-protected-resource/accounts/nope/mcp")

      assert json_response(conn, 404)["error"] == "not_found"
    end

    test "authorization-server metadata lists the endpoints and requires PKCE S256" do
      metadata =
        build_conn() |> get("/.well-known/oauth-authorization-server") |> json_response(200)

      assert metadata["issuer"] == Oauth.issuer()
      assert metadata["authorization_endpoint"] == Oauth.issuer() <> "/oauth/authorize"
      assert metadata["token_endpoint"] == Oauth.issuer() <> "/oauth/token"
      assert metadata["registration_endpoint"] == Oauth.issuer() <> "/oauth/register"
      assert metadata["code_challenge_methods_supported"] == ["S256"]

      assert metadata["scopes_supported"] ==
               ["mcp:read", "mcp:write", "mcp:decide", "mcp:policy", "mcp:webhooks"]
    end
  end

  describe "authorize" do
    test "a guest is sent to log in and brought back", %{account: account} do
      conn = get(build_conn(), "/oauth/authorize", authorize_params(account))

      assert redirected_to(conn) == "/users/log-in"
      assert get_session(conn, :user_return_to) =~ "/oauth/authorize?"
    end

    test "asks for consent, then returns a code with the state", %{user: user, account: account} do
      conn =
        user
        |> authorize(authorize_params(account, %{"state" => "xyz"}))
        |> allow_consent()

      assert %URI{host: "127.0.0.1", path: "/callback", query: query} = client_redirect(conn)
      assert %{"code" => code, "state" => "xyz"} = URI.decode_query(query)
      assert code != ""
    end

    test "the consent screen says mcp:read covers verify runs and their evidence files", %{
      user: user,
      account: account
    } do
      view =
        user |> authorize(authorize_params(account, %{"scope" => "mcp:read"})) |> consent_view()

      permission = "#oauth-consent-permission-mcp-read"

      assert has_element?(view, permission, "verify runs")
      assert has_element?(view, permission, "evidence files")
    end

    test "refuses an account the user does not belong to", %{user: user} do
      other = account_fixture()

      conn = authorize(user, authorize_params(other))

      assert response(conn, 400) =~ "invalid_target"
    end

    test "refuses a resource that is not an account MCP URL", %{user: user, account: account} do
      conn = authorize(user, authorize_params(account, %{"resource" => Oauth.issuer() <> "/mcp"}))

      assert response(conn, 400) =~ "invalid_target"
    end

    test "refuses a request that mixes a known scope with an unknown one", %{
      user: user,
      account: account
    } do
      conn = authorize(user, authorize_params(account, %{"scope" => "mcp:read everything"}))

      assert response(conn, 400) =~ "invalid_scope"
    end

    test "requires PKCE S256", %{user: user, account: account} do
      conn = authorize(user, authorize_params(account, %{"code_challenge_method" => "plain"}))

      assert response(conn, 400) =~ "code_challenge_method must be S256"
    end
  end

  describe "the mcp:decide choice" do
    @box "#oauth-consent-decide"
    @all "mcp:read mcp:write mcp:decide"

    setup do
      client =
        %{"redirect_uris" => [Oauth.redirect_uri()]} |> register() |> json_response(201)

      %{client_id: client["client_id"]}
    end

    defp screen(ctx, overrides \\ %{}) do
      params = Map.merge(%{"client_id" => ctx.client_id, "scope" => ""}, overrides)
      ctx.user |> authorize(authorize_params(ctx.account, params)) |> consent_view()
    end

    defp ticked?(view), do: has_element?(view, @box <> "[checked]")

    defp allow(ctx, opts \\ []) do
      opts = Keyword.merge([client_id: ctx.client_id, scope: nil], opts)
      token_response(ctx.user, ctx.account, opts)
    end

    defp refresh(ctx, response, scope, body \\ %{}, query \\ %{}) do
      build_conn()
      |> post(
        "/oauth/token?" <> URI.encode_query(query),
        Map.merge(body, %{
          "grant_type" => "refresh_token",
          "refresh_token" => response["refresh_token"],
          "client_id" => ctx.client_id,
          "scope" => scope,
          "resource" => Oauth.account_mcp_url(ctx.account.slug)
        })
      )
      |> json_response(200)
    end

    # A box changed before the page connects would be reset by the join, and
    # Allow would send the form as a plain GET.
    test "cannot be made before the page is connected, which then says why", ctx do
      params = authorize_params(ctx.account, %{"client_id" => ctx.client_id, "scope" => ""})
      conn = authorize(ctx.user, params)

      for query <- ["", "?consent[decide]=true&decide=true"] do
        page = conn |> recycle() |> get("/oauth/consent" <> query)
        html = page |> html_response(200) |> LazyHTML.from_document()
        found? = &(html |> LazyHTML.query(&1) |> Enum.any?())

        assert found?.("[inert] " <> @box)
        for id <- ~w(allow deny), do: assert(found?.("#oauth-consent-#{id}[disabled]"))
        assert found?.("#oauth-consent-connecting")
        # Outside the review, which narrow screens hide until the last step.
        refute found?.("#oauth-consent-review #oauth-consent-connecting")
        refute found?.(@box <> "[checked]")
      end

      {:ok, view, _html} = conn |> recycle() |> live("/oauth/consent?consent[decide]=true")
      refute has_element?(view, "[inert]")
      for id <- ~w(allow deny), do: refute(has_element?(view, "#oauth-consent-#{id}[disabled]"))
      refute has_element?(view, "#oauth-consent-connecting")
      refute ticked?(view)
    end

    test "is offered unticked to a client that did not ask, and left out", ctx do
      view = screen(ctx)
      assert has_element?(view, @box)
      refute ticked?(view)
      assert has_element?(view, "#oauth-consent-permission-mcp-read")
      assert has_element?(view, "#oauth-consent-permission-mcp-write")

      assert allow(ctx)["scope"] == "mcp:read mcp:write"
    end

    test "is given at one sign-in, kept by a refresh, and taken back at another", ctx do
      assert allow(ctx)["scope"] == "mcp:read mcp:write"

      # A client the member allowed before is asked again.
      refute ticked?(screen(ctx))
      given = allow(ctx, decide: true)
      assert given["scope"] == @all

      refreshed = refresh(ctx, given, "mcp:read mcp:write")
      assert refreshed["scope"] == @all
      mcp = %{account: ctx.account, token: refreshed["access_token"]}
      # Past the scope check, the made-up project is what is refused.
      move = %{"project" => "nope", "change_id" => "a", "to" => "backlog"}
      assert {:error, "The account has no project" <> _} = call_tool(mcp, "move_change", move)

      assert ticked?(screen(ctx))
      taken = allow(ctx, decide: false)
      assert taken["scope"] == "mcp:read mcp:write"
      refute ticked?(screen(ctx))

      refreshed = refresh(ctx, taken, @all)
      assert refreshed["scope"] == "mcp:read mcp:write"
      mcp = %{mcp | token: refreshed["access_token"]}
      conn = mcp_post(mcp, "tools/call", %{"name" => "move_change", "arguments" => move})
      assert json_response(conn, 403)["error"] == "insufficient_scope"
    end

    # Boruta also takes parameters from an unsigned JWT, sent or linked to.
    test "is kept by a refresh that names scopes in a request object", ctx do
      forms = [
        %{"request" => request_object(%{"scope" => "mcp:read"})},
        %{"request" => request_object(%{"scope" => "mcp:read other"})},
        %{"request_uri" => "http://127.0.0.1:1/request.jwt"}
      ]

      for form <- forms, {body, query} <- [{form, %{}}, {%{}, form}] do
        given = allow(ctx, decide: true)
        assert refresh(ctx, given, "", body, query)["scope"] == @all, inspect({body, query})
      end
    end

    test "starts ticked for a client that asks, whatever was chosen before", ctx do
      assert allow(ctx, decide: false)["scope"] == "mcp:read mcp:write"
      view = screen(ctx, %{"scope" => "mcp:read mcp:decide"})
      assert ticked?(view)
      refute has_element?(view, "#oauth-consent-permission-mcp-decide")
      refute has_element?(view, "#oauth-consent-permission-mcp-write")

      assert allow(ctx, scope: "mcp:read mcp:decide")["scope"] == "mcp:read mcp:decide"
      assert allow(ctx, scope: "mcp:read mcp:decide", decide: false)["scope"] == "mcp:read"
    end

    test "is remembered per account and member, through a rename of the account", ctx do
      allow(ctx, decide: true)
      other = account_fixture()
      account_user_fixture(other, ctx.user)
      refute ticked?(screen(%{ctx | account: other}))

      mate = user_fixture()
      account_user_fixture(ctx.account, mate)
      refute ticked?(screen(%{ctx | user: mate}))

      {:ok, renamed} = GoodFlows.Accounts.rename_account(ctx.account, ctx.account.slug <> "-new")
      assert ticked?(screen(%{ctx | account: renamed}))
      # The newest choice counts, whichever of the account's URLs it was made at.
      GoodFlows.Repo.update_all(GoodFlows.Oauth.Consent,
        set: [updated_at: ~U[2026-01-01 00:00:00Z]]
      )

      allow(%{ctx | account: renamed}, decide: false)
      refute ticked?(screen(ctx))
    end

    test "is not remembered once the server dropped the client's consent", ctx do
      allow(ctx, decide: true)
      assert ticked?(screen(ctx))
      Consent.revoke_for_client(ctx.client_id)
      refute ticked?(screen(ctx))
    end

    test "is not remembered once the client's metadata adds a redirect address", ctx do
      url = "https://client.example/metadata.json"
      ctx = %{ctx | client_id: url}
      oauth = Application.fetch_env!(:good_flows, :oauth)

      serve = fn redirects ->
        document = Jason.encode!(%{"client_id" => url, "redirect_uris" => redirects})
        headers = %{"content-type" => ["application/json"]}
        http = fn ^url, _ips -> {:ok, %{status: 200, headers: headers, body: document}} end
        fetch = [cimd_dns: fn _host -> {:ok, [{93, 184, 216, 34}]} end, cimd_http: http]
        Application.put_env(:good_flows, :oauth, Keyword.merge(oauth, fetch))
        MetadataCache.reset()
      end

      on_exit(fn ->
        Application.put_env(:good_flows, :oauth, oauth)
        MetadataCache.reset()
      end)

      serve.([Oauth.redirect_uri(), "http://127.0.0.1/other"])
      assert allow(ctx, decide: true)["scope"] == @all
      assert ticked?(screen(ctx))

      # Dropping an address, or reading the same ones again, changes nothing.
      serve.([Oauth.redirect_uri()])
      assert ticked?(screen(ctx))
      serve.([Oauth.redirect_uri()])
      assert ticked?(screen(ctx))

      serve.([Oauth.redirect_uri(), "http://127.0.0.1/added"])
      refute ticked?(screen(ctx))
    end

    test "is not remembered for the shared local client", ctx do
      ctx = %{ctx | client_id: Oauth.client_id()}
      asked = %{"scope" => "mcp:read mcp:decide"}
      assert ticked?(screen(ctx, asked))
      assert allow(ctx, scope: asked["scope"])["scope"] == "mcp:read mcp:decide"
      refute ticked?(screen(ctx, %{"scope" => "mcp:read"}))
    end

    test "cannot be unticked when it is all the client asked for", ctx do
      conn =
        authorize(
          ctx.user,
          authorize_params(ctx.account, %{"client_id" => ctx.client_id, "scope" => "mcp:decide"})
        )

      view = consent_view(conn)
      assert ticked?(view)
      refute has_element?(view, "#oauth-consent-allow[disabled]")

      form = form(view, "#oauth-consent-form", %{"consent" => %{"decide" => "false"}})
      render_change(form)
      assert has_element?(view, "#oauth-consent-allow[disabled]")
      assert has_element?(view, "#oauth-consent-nothing span")

      # The server refuses it too, whatever the button shows.
      render_submit(form)
      assert has_element?(view, "#oauth-consent-form")
      assert GoodFlows.Repo.aggregate(GoodFlows.Oauth.Consent, :count) == 0

      assert allow(ctx, scope: "mcp:decide", decide: true)["scope"] == "mcp:decide"
    end

    test "is enforced by the server, not by the address the browser returns with", ctx do
      params = authorize_params(ctx.account, %{"client_id" => ctx.client_id, "scope" => ""})
      conn = authorize(ctx.user, params)
      view = consent_view(conn)

      {:error, {:redirect, %{to: path}}} =
        view |> form("#oauth-consent-form") |> render_submit()

      %URI{path: "/oauth/authorize", query: query} = URI.parse(path)
      query = URI.decode_query(query)
      back = &(conn |> recycle() |> get("/oauth/authorize", &1))

      # A choice that is missing or changed is asked for again.
      for choice <- [nil, "", "made-up", query["consent_ok"] <> "x"] do
        again = Map.put(params, "consent_ok", choice)
        assert redirected_to(back.(again)) == "/oauth/consent"
      end

      # The scopes come from the choice, whatever the query asks for.
      asked = back.(%{query | "scope" => @all})
      code = code_from_redirect(asked)

      assert GoodFlows.Repo.one!(
               from t in "oauth_tokens", where: t.value == ^code, select: t.scope
             ) ==
               "mcp:read mcp:write"

      # A choice counts only in the session whose screen it was made on, even
      # while that session has a screen of its own open.
      mate = user_fixture()
      account_user_fixture(ctx.account, mate)

      for user <- [ctx.user, mate] do
        other = authorize(user, params)
        nonce = get_session(other, :oauth_consent_nonce)
        assert is_binary(nonce)
        taken = other |> recycle() |> get("/oauth/authorize", query)
        assert redirected_to(taken) == "/oauth/consent"

        # The same request with that session's own choice does get a code.
        own = %{query | "consent_ok" => ConsentChoice.sign(nonce, ["mcp:read"], [])}
        assert other |> recycle() |> get("/oauth/authorize", own) |> code_from_redirect()
      end

      # A choice is good for one code.
      again = asked |> recycle() |> get("/oauth/authorize", query)
      assert redirected_to(again) == "/oauth/consent"
    end

    # A node of the previous release reads only `scope`, not the choice.
    test "is named in the address the browser returns with, which never ticks the box", ctx do
      ctx = %{ctx | client_id: Oauth.client_id()}

      for {asked, decide, named, ticked} <- [
            {"", true, @all, false},
            {"", false, "mcp:read mcp:write", false},
            {"mcp:read mcp:decide", false, "mcp:read", true}
          ] do
        params = authorize_params(ctx.account, %{"client_id" => ctx.client_id, "scope" => asked})
        conn = authorize(ctx.user, params)
        fields = %{"consent" => %{"decide" => to_string(decide)}}

        {:error, {:redirect, %{to: path}}} =
          conn |> consent_view() |> form("#oauth-consent-form", fields) |> render_submit()

        query = URI.decode_query(URI.parse(path).query)
        assert query["scope"] == named

        # Reopened later, the link asks again for what the client asked for.
        back = conn |> recycle() |> get(path)
        assert code_from_redirect(back)
        assert back |> recycle() |> get(path) |> consent_view() |> ticked?() == ticked

        # So does the link after another request took over the session.
        params = authorize_params(ctx.account, %{"scope" => "mcp:write"})
        again = back |> recycle() |> get("/oauth/authorize", params) |> recycle() |> get(path)
        view = consent_view(again)
        assert ticked?(view) == ticked
        assert has_element?(view, "#oauth-consent-permission-mcp-read")
      end
    end

    test "is separate from the mcp:policy choice, which works the same way", ctx do
      policy = "#oauth-consent-policy"
      boxes = fn view -> {ticked?(view), has_element?(view, policy <> "[checked]")} end

      # Offered unticked to a client that did not ask, and left out.
      view = screen(ctx)
      assert has_element?(view, policy)
      assert has_element?(view, policy <> "-description", "owner or admin")
      assert boxes.(view) == {false, false}
      assert allow(ctx)["scope"] == "mcp:read mcp:write"

      # Given to a client that never asks, kept by a refresh, remembered.
      given = allow(ctx, policy: true)
      assert given["scope"] == "mcp:read mcp:write mcp:policy"
      assert refresh(ctx, given, "mcp:read")["scope"] == "mcp:read mcp:write mcp:policy"
      assert boxes.(screen(ctx)) == {false, true}

      assert allow(ctx, policy: false, decide: true)["scope"] == @all
      assert boxes.(screen(ctx)) == {true, false}
      assert allow(ctx, policy: true)["scope"] == @all <> " mcp:policy"

      # Taken back, a refresh does not bring it back.
      taken = allow(ctx, policy: false, decide: false)
      assert refresh(ctx, taken, @all <> " mcp:policy")["scope"] == "mcp:read mcp:write"

      # Asked for, it starts ticked and is no entry of the list.
      view = screen(ctx, %{"scope" => "mcp:read mcp:policy"})
      assert boxes.(view) == {false, true}
      refute has_element?(view, "#oauth-consent-permission-mcp-policy")
      assert allow(ctx, scope: "mcp:read mcp:policy", policy: false)["scope"] == "mcp:read"

      # The shared local client has no memory.
      local = %{ctx | client_id: Oauth.client_id()}
      assert allow(local, policy: true)["scope"] == "mcp:read mcp:write mcp:policy"
      assert boxes.(screen(local)) == {false, false}
    end

    test "and the mcp:policy one cannot both be left out when nothing else was asked for", ctx do
      asked = %{"client_id" => ctx.client_id, "scope" => "mcp:decide mcp:policy"}
      view = ctx.user |> authorize(authorize_params(ctx.account, asked)) |> consent_view()
      choose = &form(view, "#oauth-consent-form", %{"consent" => &1})

      render_change(choose.(%{"decide" => "false", "policy" => "false"}))
      assert has_element?(view, "#oauth-consent-allow[disabled]")
      assert has_element?(view, "#oauth-consent-nothing span")
      render_submit(choose.(%{"decide" => "false", "policy" => "false"}))
      assert GoodFlows.Repo.aggregate(GoodFlows.Oauth.Consent, :count) == 0

      render_change(choose.(%{"decide" => "false", "policy" => "true"}))
      refute has_element?(view, "#oauth-consent-allow[disabled]")

      assert allow(ctx, scope: asked["scope"], decide: false)["scope"] == "mcp:policy"

      # A box the client did not ask for is enough.
      only_policy = allow(ctx, scope: "mcp:decide", decide: false, policy: true)
      assert only_policy["scope"] == "mcp:policy"
    end

    # During a rolling deploy an old node holds the scope list Boruta cached
    # before this scope existed, and replicates it to a new one.
    test "works while Boruta's replicated cache still holds the old scopes", ctx do
      old = for name <- ~w(mcp:read mcp:write), do: %Scope{name: name, public: true}
      ScopeStore.put_public(old)
      on_exit(fn -> ScopeStore.invalidate(:public) end)

      assert allow(ctx, decide: true)["scope"] == @all
      assert allow(ctx, scope: @all)["scope"] == @all
    end
  end

  # An unsigned JWT with request parameters (RFC 9101), which Boruta reads.
  defp request_object(claims) do
    encode = &(&1 |> Jason.encode!() |> Base.url_encode64(padding: false))
    encode.(%{"alg" => "HS256", "typ" => "JWT"}) <> "." <> encode.(claims) <> ".c2ln"
  end

  describe "token" do
    # The endpoint checks the account and Boruta issues the token, so both must
    # read the same request: here one would see a code for the first account,
    # the other a refresh of the second account's token.
    test "a refresh token cannot be turned into a token for another account", %{
      user: user,
      account: account
    } do
      other = account_fixture()
      account_user_fixture(other, user)
      held = token_response(user, account, scope: "mcp:read")
      given = token_response(user, other, scope: "mcp:read mcp:write", decide: true)
      resource = Oauth.account_mcp_url(account.slug)

      seen = %{
        "grant_type" => "authorization_code",
        "code" => held["access_token"],
        "resource" => resource
      }

      claims = %{"grant_type" => "refresh_token", "refresh_token" => given["refresh_token"]}
      hidden = %{"request" => request_object(claims)}
      client = %{"client_id" => Oauth.client_id()}

      for {query, body} <- [
            {seen, Map.merge(client, hidden)},
            {Map.merge(seen, hidden), client},
            {seen, Map.merge(client, claims)}
          ] do
        conn = post(build_conn(), "/oauth/token?" <> URI.encode_query(query), body)
        assert json_response(conn, 400)["error"] == "invalid_target"
      end

      scopes = from t in "oauth_tokens", where: t.resource == ^resource, select: t.scope
      assert scopes |> GoodFlows.Repo.all() |> Enum.uniq() == ["mcp:read"]
    end

    test "the code cannot be redeemed for a different account", %{user: user, account: account} do
      other = account_fixture()
      account_user_fixture(other, user)
      {verifier, challenge} = pkce_pair()

      code =
        user
        |> authorize(authorize_params(account, %{"code_challenge" => challenge}))
        |> allow_consent()
        |> code_from_redirect()

      conn =
        post(build_conn(), "/oauth/token", %{
          "grant_type" => "authorization_code",
          "code" => code,
          "redirect_uri" => Oauth.redirect_uri(),
          "client_id" => Oauth.client_id(),
          "code_verifier" => verifier,
          "resource" => Oauth.account_mcp_url(other.slug)
        })

      assert json_response(conn, 400)["error"] == "invalid_target"
    end

    test "a refresh token yields a new token for the same account", %{
      user: user,
      account: account
    } do
      %{"refresh_token" => refresh, "scope" => "mcp:read mcp:write"} =
        token_response(user, account)

      refreshed =
        build_conn()
        |> post("/oauth/token", %{
          "grant_type" => "refresh_token",
          "refresh_token" => refresh,
          "client_id" => Oauth.client_id(),
          "resource" => Oauth.account_mcp_url(account.slug)
        })
        |> json_response(200)

      mcp = %{account: account, token: refreshed["access_token"]}
      assert mcp_post(mcp, "tools/list", %{}).status == 200
    end
  end

  describe "dynamic client registration" do
    test "registers a public client with a loopback redirect" do
      client =
        %{"client_name" => "Inspector", "redirect_uris" => ["http://127.0.0.1:6274/callback"]}
        |> register()
        |> json_response(201)

      assert client["token_endpoint_auth_method"] == "none"
      assert client["redirect_uris"] == ["http://127.0.0.1:6274/callback"]
      assert %{} = Oauth.get_client(client["client_id"])
    end

    test "refuses a redirect that is neither loopback nor allowlisted" do
      conn = register(%{"redirect_uris" => ["https://evil.example/callback"]})

      assert json_response(conn, 400)["error"] == "invalid_redirect_uri"
    end

    test "refuses a body over the limit" do
      conn =
        register(%{
          "client_name" => String.duplicate("a", 20_000),
          "redirect_uris" => ["http://127.0.0.1/callback"]
        })

      assert json_response(conn, 400)["error"] == "invalid_client_metadata"
    end
  end
end
