defmodule GoodFlows.MCPCase do
  @moduledoc """
  Test case for calling an account's MCP endpoint over its Phoenix mount.

  `setup_mcp_account/1` creates a user, an account they own and an access token
  obtained through the real OAuth flow (authorize, consent, PKCE token
  exchange). `call_tool/3` sends one stateless MCP 2026-07-28 `tools/call`
  request and returns the decoded tool result.
  """

  use ExUnit.CaseTemplate

  import GoodFlows.AccountsFixtures
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import Plug.Conn

  alias GoodFlows.Oauth
  alias Plug.Adapters.Test.Conn, as: TestConn

  @endpoint GoodFlowsWeb.Endpoint
  @protocol "2026-07-28"

  using do
    quote do
      @endpoint GoodFlowsWeb.Endpoint

      import GoodFlows.AccountsFixtures
      import GoodFlows.MCPCase
      import Phoenix.ConnTest
      import Plug.Conn
    end
  end

  setup tags do
    GoodFlows.DataCase.setup_sandbox(tags)
    :ok = Oauth.Provisioning.provision()
    :ok
  end

  @doc "Setup: a user, an account they own and a read+write token for it, as `mcp`."
  def setup_mcp_account(_context) do
    user = user_fixture()
    account = account_fixture()
    account_user_fixture(account, user, :owner)

    %{user: user, account: account, mcp: %{account: account, token: access_token(user, account)}}
  end

  @doc "The MCP path of an account."
  def mcp_path(account), do: "/accounts/#{account.slug}/mcp"

  @doc """
  Runs the OAuth flow as `user` for `account` and returns the access token.

  Options: `:scope` (default `mcp:read mcp:write`; nil sends none),
  `:client_id` (default the shared local client), and `:decide` and `:policy`,
  as in `allow_consent/2`.
  """
  def access_token(user, account, opts \\ []) do
    token_response(user, account, opts)["access_token"]
  end

  @doc "Like `access_token/3`, but returns the whole token endpoint response."
  def token_response(user, account, opts \\ []) do
    {verifier, challenge} = pkce_pair()
    resource = Oauth.account_mcp_url(account.slug)
    client_id = Keyword.get(opts, :client_id, Oauth.client_id())
    scope = Keyword.get(opts, :scope, "mcp:read mcp:write")

    code =
      build_conn()
      |> GoodFlowsWeb.ConnCase.log_in_user(user)
      |> get("/oauth/authorize", %{
        "response_type" => "code",
        "client_id" => client_id,
        "redirect_uri" => Oauth.redirect_uri(),
        "code_challenge" => challenge,
        "code_challenge_method" => "S256",
        "scope" => scope || "",
        "state" => "test-state",
        "resource" => resource
      })
      |> allow_consent(opts)
      |> code_from_redirect()

    build_conn()
    |> post("/oauth/token", %{
      "grant_type" => "authorization_code",
      "code" => code,
      "redirect_uri" => Oauth.redirect_uri(),
      "client_id" => client_id,
      "code_verifier" => verifier,
      "resource" => resource
    })
    |> json_response(200)
  end

  @doc """
  Runs the OAuth flow as the owner or admin `approver`, connecting the
  service identity `service` with `projects` (`%{project_id => scopes}`),
  and returns the token endpoint response.

  Options: `:scope` (what the client asks for, default every scope but
  `mcp:policy`) and `:client_id` (default the shared local client).
  """
  def service_token_response(approver, account, service, projects, opts \\ []) do
    {verifier, challenge} = pkce_pair()
    resource = Oauth.account_mcp_url(account.slug)
    client_id = Keyword.get(opts, :client_id, Oauth.client_id())

    code =
      build_conn()
      |> GoodFlowsWeb.ConnCase.log_in_user(approver)
      |> get("/oauth/authorize", %{
        "response_type" => "code",
        "client_id" => client_id,
        "redirect_uri" => Oauth.redirect_uri(),
        "code_challenge" => challenge,
        "code_challenge_method" => "S256",
        "scope" => Keyword.get(opts, :scope, "mcp:read mcp:write mcp:decide"),
        "state" => "test-state",
        "resource" => resource
      })
      |> allow_service_consent(service, projects)
      |> code_from_redirect()

    build_conn()
    |> post("/oauth/token", %{
      "grant_type" => "authorization_code",
      "code" => code,
      "redirect_uri" => Oauth.redirect_uri(),
      "client_id" => client_id,
      "code_verifier" => verifier,
      "resource" => resource
    })
    |> json_response(200)
  end

  @doc """
  On the consent screen an authorize request redirected to, chooses
  `service` as the actor, ticks each project of `projects` with exactly its
  scopes, allows, and follows the way back to the authorize endpoint.
  """
  def allow_service_consent(conn, service, projects) do
    view = consent_view(conn)
    choose_service(view, service, projects)

    {:error, {:redirect, %{to: authorize_path}}} =
      view |> form("#oauth-consent-form") |> render_submit()

    conn |> recycle() |> get(authorize_path)
  end

  @doc "Chooses `service` and ticks exactly `projects`' scopes on a consent view."
  def choose_service(view, service, projects) do
    view
    |> form("#oauth-consent-form", %{"consent" => %{"actor" => service.id}})
    |> render_change()

    selected = Map.new(projects, fn {id, _scopes} -> {id, %{"selected" => "true"}} end)

    view
    |> form("#oauth-consent-form", %{"consent" => %{"projects" => selected}})
    |> render_change()

    boxes =
      Map.new(projects, fn {id, scopes} ->
        offered =
          for scope <- ~w(mcp:read mcp:write mcp:decide mcp:webhooks),
              has_element?(
                view,
                "input[name='consent[projects][#{id}][#{scope}]'][type=checkbox]"
              ),
              into: %{},
              do: {scope, to_string(scope in scopes)}

        {id, Map.put(offered, "selected", "true")}
      end)

    view |> form("#oauth-consent-form", %{"consent" => %{"projects" => boxes}}) |> render_change()
    view
  end

  @doc "A PKCE `{verifier, S256 challenge}` pair."
  def pkce_pair do
    verifier = 32 |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false)
    challenge = :sha256 |> :crypto.hash(verifier) |> Base.url_encode64(padding: false)
    {verifier, challenge}
  end

  @doc """
  Allows the request on the consent screen an authorize request redirected
  to. `decide: true` or `false` ticks or unticks `mcp:decide` first, and
  `policy:` does the same for `mcp:policy`; without them the boxes stay as the
  screen shows them.
  """
  def allow_consent(conn, opts \\ []) do
    view = consent_view(conn)

    choices = for {key, value} <- Keyword.take(opts, [:decide, :policy]), do: {key, "#{value}"}
    fields = if choices == [], do: %{}, else: %{"consent" => Map.new(choices)}

    {:error, {:redirect, %{to: authorize_path}}} =
      view |> form("#oauth-consent-form", fields) |> render_submit()

    conn |> recycle() |> get(authorize_path)
  end

  @doc "The consent screen an authorize request redirected to."
  def consent_view(conn) do
    assert redirected_to(conn) == "/oauth/consent"
    {:ok, view, _html} = conn |> recycle() |> live("/oauth/consent")
    view
  end

  @doc "Where the authorize page sends the browser: the client's redirect URI with its query."
  def client_redirect(conn) do
    [url] =
      conn
      |> html_response(200)
      |> LazyHTML.from_document()
      |> LazyHTML.query("#oauth-redirect-continue")
      |> LazyHTML.attribute("href")

    URI.parse(url)
  end

  @doc "The authorization code handed back to the client."
  def code_from_redirect(conn) do
    conn |> client_redirect() |> Map.fetch!(:query) |> URI.decode_query() |> Map.fetch!("code")
  end

  @doc """
  POSTs a raw JSON-RPC request to an account's MCP endpoint and returns the conn.

  `mcp` is `%{account: account, token: token}`. A nil token sends no
  `Authorization` header.
  """
  def mcp_post(mcp, method, params, extra_headers \\ []) do
    headers = [{"content-type", "application/json"} | modern_headers(method)] ++ extra_headers
    mcp_post_body(mcp, method |> mcp_request(params) |> Jason.encode!(), headers)
  end

  @doc "The headers of a stateless MCP 2026-07-28 request, without a content type."
  def modern_headers(method) do
    [
      {"accept", "application/json"},
      {"mcp-protocol-version", @protocol},
      {"mcp-method", method}
    ]
  end

  @doc "A stateless MCP 2026-07-28 JSON-RPC request."
  def mcp_request(method, params) do
    meta = %{
      "io.modelcontextprotocol/protocolVersion" => @protocol,
      "io.modelcontextprotocol/clientCapabilities" => %{}
    }

    %{
      "jsonrpc" => "2.0",
      "id" => 1,
      "method" => method,
      "params" => Map.put(params, "_meta", meta)
    }
  end

  @doc "POSTs `body` as it is to an account's MCP endpoint and returns the conn."
  def mcp_post_body(mcp, body, headers) do
    (bearer(mcp[:token]) ++ headers)
    |> Enum.reduce(build_conn(), fn {key, value}, conn -> put_req_header(conn, key, value) end)
    # `post/3` refuses a body without a content type.
    |> TestConn.conn(:post, mcp_path(mcp.account), body)
    |> @endpoint.call(@endpoint.init([]))
  end

  defp bearer(nil), do: []
  defp bearer(token), do: [{"authorization", "Bearer " <> token}]

  @doc "Calls a tool and returns `{:ok, structured_content}` or `{:error, text}`."
  def call_tool(mcp, name, arguments \\ %{}) do
    conn =
      mcp_post(mcp, "tools/call", %{"name" => name, "arguments" => arguments}, [
        {"mcp-name", name}
      ])

    result = json_response(conn, 200)["result"]

    if result["isError"] do
      {:error, result["content"] |> List.first() |> Map.get("text")}
    else
      {:ok, result["structuredContent"]}
    end
  end
end
