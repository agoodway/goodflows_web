defmodule GoodFlowsWeb.OauthTest do
  use GoodFlows.MCPCase, async: false

  import Phoenix.LiveViewTest, only: [has_element?: 3, live: 2]

  alias GoodFlows.Oauth
  alias GoodFlowsWeb.ConnCase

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
      assert metadata["scopes_supported"] == ["mcp:read", "mcp:write"]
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
      conn = authorize(user, authorize_params(account, %{"scope" => "mcp:read"}))
      {:ok, view, _html} = conn |> recycle() |> live("/oauth/consent")
      permission = "#oauth-consent-permission-mcp-read"

      assert has_element?(view, permission, "verify runs")
      assert has_element?(view, permission, "evidence files")
    end

    test "does not ask again once this client was allowed for this account", %{
      user: user,
      account: account
    } do
      client =
        build_conn()
        |> put_req_header("content-type", "application/json")
        |> post("/oauth/register", Jason.encode!(%{"redirect_uris" => [Oauth.redirect_uri()]}))
        |> json_response(201)

      params = authorize_params(account, %{"client_id" => client["client_id"]})
      user |> authorize(params) |> allow_consent()

      conn = authorize(user, params)

      assert %{"code" => _} =
               conn |> client_redirect() |> Map.fetch!(:query) |> URI.decode_query()

      # Another account of the same user is a different grant.
      other = account_fixture()
      account_user_fixture(other, user)
      conn = authorize(user, authorize_params(other, %{"client_id" => client["client_id"]}))
      assert redirected_to(conn) == "/oauth/consent"
    end

    test "the shared local client is asked for consent every time", %{
      user: user,
      account: account
    } do
      user |> authorize(authorize_params(account)) |> allow_consent()

      assert redirected_to(authorize(user, authorize_params(account))) == "/oauth/consent"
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

  describe "token" do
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
    defp register(body) do
      build_conn()
      |> put_req_header("content-type", "application/json")
      |> post("/oauth/register", Jason.encode!(body))
    end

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
