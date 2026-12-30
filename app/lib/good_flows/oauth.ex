defmodule GoodFlows.Oauth do
  @moduledoc """
  Local OAuth configuration, DCR allowlist, and seed helpers.
  """

  alias Boruta.Ecto.Client
  alias GoodFlows.AccountContext
  alias GoodFlows.Accounts.Account
  alias GoodFlows.Oauth.Clients
  alias GoodFlows.Oauth.Provisioning
  alias GoodFlows.Oauth.Registration

  @public_grant_types ["authorization_code", "refresh_token", "revoke", "introspect"]
  @loopback_hosts MapSet.new(["127.0.0.1", "localhost", "::1"])
  @authorize_param_keys ~w(response_type client_id redirect_uri state scope code_challenge code_challenge_method nonce resource)

  @doc "Configured issuer URL."
  @spec issuer() :: String.t()
  def issuer, do: Keyword.fetch!(oauth_env(), :issuer)

  @doc "True when the configured issuer is HTTPS with a host."
  @spec https_issuer?() :: boolean()
  def https_issuer? do
    match?(
      %URI{scheme: "https", host: host} when is_binary(host) and host != "",
      URI.parse(issuer())
    )
  end

  @doc "Canonical MCP resource URL for an account slug."
  @spec account_mcp_url(String.t()) :: String.t()
  def account_mcp_url(slug) when is_binary(slug) do
    issuer() <> "/accounts/" <> slug <> "/mcp"
  end

  @doc "Seeded public client redirect URI."
  @spec redirect_uri() :: String.t()
  def redirect_uri, do: Keyword.fetch!(oauth_env(), :redirect_uri)

  @doc "Seeded public client id."
  @spec client_id() :: String.t()
  def client_id, do: Keyword.fetch!(oauth_env(), :client_id)

  @doc "Supported OAuth scopes."
  @spec scopes() :: [String.t()]
  def scopes, do: Keyword.fetch!(oauth_env(), :scopes)

  @doc "The scopes of an authorization request that names none."
  @spec default_scopes() :: [String.t()]
  def default_scopes, do: Keyword.fetch!(oauth_env(), :default_scopes)

  @doc "The scopes a member chooses with a checkbox on the consent screen."
  @spec choice_scopes() :: [String.t()]
  def choice_scopes, do: scopes() -- default_scopes()

  @doc """
  Parses a space-delimited scope string.

  Absent or empty values mean `default_scopes/0`. Any unsupported
  member makes the complete request `invalid_scope`.
  """
  @spec parse_scope(String.t() | nil) :: {:ok, [String.t()]} | {:error, :invalid_scope}
  def parse_scope(scope) when is_binary(scope) or is_nil(scope) do
    names = String.split(scope || "", " ", trim: true)
    allowed = scopes()

    cond do
      names == [] -> {:ok, default_scopes()}
      Enum.any?(names, &(&1 not in allowed)) -> {:error, :invalid_scope}
      true -> {:ok, Enum.uniq(names)}
    end
  end

  def parse_scope(_), do: {:error, :invalid_scope}

  @doc "Granted scopes for a valid request, or `[]` when the request is invalid."
  @spec requested_scopes(String.t() | nil) :: [String.t()]
  def requested_scopes(scope) do
    case parse_scope(scope) do
      {:ok, names} -> names
      {:error, :invalid_scope} -> []
    end
  end

  @doc "True when `resource` is the exact MCP URL of an active account."
  @spec valid_resource?(term()) :: boolean()
  def valid_resource?(value) when is_binary(value) do
    match?({:ok, _}, fetch_account_resource(value))
  end

  def valid_resource?(_), do: false

  @doc "Resolves an active account from an exact MCP resource URL."
  @spec fetch_account_resource(term()) :: {:ok, Account.t()} | :error
  def fetch_account_resource(resource) when is_binary(resource) do
    case account_slug_from_resource(resource) do
      {:ok, slug} -> ok_active_account(AccountContext.get_active_account_by_slug(slug))
      :error -> :error
    end
  end

  def fetch_account_resource(_), do: :error

  @doc "Reads an OAuth request parameter from query or body params."
  @spec request_param(Plug.Conn.t(), String.t()) :: String.t() | nil
  def request_param(%Plug.Conn{} = conn, key) when is_binary(key) do
    fetched_param(conn.params, key) || fetched_param(conn.query_params, key) ||
      fetched_param(conn.body_params, key)
  end

  @doc "Query keys persisted on the login/consent session."
  @spec authorize_param_keys() :: [String.t()]
  def authorize_param_keys, do: @authorize_param_keys

  @doc "Looks up a Boruta client by UUID or stored HTTPS client identifier."
  @spec get_client(term()) :: Client.t() | nil
  def get_client(client_id) when is_binary(client_id) do
    Clients.get(client_id)
  end

  def get_client(_), do: nil

  @doc "Resolves a client through pre-registration, CIMD, then stored DCR."
  @spec resolve_client(term()) :: {:ok, Client.t(), atom()} | {:error, atom()}
  def resolve_client(client_id) when is_binary(client_id) do
    Clients.resolve(client_id)
  end

  def resolve_client(_), do: {:error, :invalid_client}

  @doc "Resolve a client (including CIMD fetch) and rewrite `client_id` to the stored UUID."
  @spec bind_resolved_client(Plug.Conn.t()) :: Plug.Conn.t()
  def bind_resolved_client(%Plug.Conn{} = conn), do: bind_client(conn, :resolved)

  @doc "Look up a stored client and rewrite a non-UUID `client_id` to the stored UUID."
  @spec bind_stored_client(Plug.Conn.t()) :: Plug.Conn.t()
  def bind_stored_client(%Plug.Conn{} = conn), do: bind_client(conn, :stored)

  @doc "True when a member's earlier choice may pre-tick the consent screen for this client."
  @spec unique_identity?(Client.t() | atom()) :: boolean()
  def unique_identity?(basis) when basis in [:preregistered, :cimd, :dcr], do: true
  def unique_identity?(%Client{} = client), do: unique_identity?(identity_basis(client))
  def unique_identity?(_), do: false

  @doc "How the client's identity is established."
  @spec identity_basis(Client.t()) :: atom()
  def identity_basis(%Client{} = client), do: Clients.identity_basis(client)

  @doc "RFC 9728 path-inserted metadata URL for an account slug."
  @spec protected_resource_metadata_url(String.t()) :: String.t()
  def protected_resource_metadata_url(slug) when is_binary(slug) do
    issuer() <> "/.well-known/oauth-protected-resource/accounts/" <> slug <> "/mcp"
  end

  @doc "RFC 8414 metadata URL."
  @spec authorization_server_metadata_url() :: String.t()
  def authorization_server_metadata_url, do: issuer() <> "/.well-known/oauth-authorization-server"

  @doc "Dynamic client registration endpoint."
  @spec registration_endpoint() :: String.t()
  def registration_endpoint, do: issuer() <> "/oauth/register"

  @doc "RFC 9728 protected-resource metadata for an account slug."
  @spec protected_resource_metadata(String.t()) :: map()
  def protected_resource_metadata(slug) when is_binary(slug) do
    %{
      "resource" => account_mcp_url(slug),
      "authorization_servers" => [issuer()],
      "scopes_supported" => scopes(),
      "bearer_methods_supported" => ["header"]
    }
  end

  @doc "RFC 8414 authorization-server metadata."
  @spec authorization_server_metadata() :: map()
  def authorization_server_metadata do
    issuer = issuer()

    %{
      "issuer" => issuer,
      "authorization_endpoint" => issuer <> "/oauth/authorize",
      "token_endpoint" => issuer <> "/oauth/token",
      "registration_endpoint" => registration_endpoint(),
      "introspection_endpoint" => issuer <> "/oauth/introspect",
      "revocation_endpoint" => issuer <> "/oauth/revoke",
      "response_types_supported" => ["code"],
      "grant_types_supported" => ["authorization_code", "refresh_token"],
      "code_challenge_methods_supported" => ["S256"],
      "token_endpoint_auth_methods_supported" => [
        "none",
        "client_secret_post",
        "client_secret_basic"
      ],
      "scopes_supported" => scopes()
    }
  end

  @doc """
  Registers a public PKCE client when every redirect URI is allowlisted.
  """
  @spec register_dynamic_client(map(), keyword()) ::
          {:ok, Client.t()} | {:error, atom(), String.t()}
  def register_dynamic_client(params, opts \\ []) when is_map(params) do
    Registration.register(params, opts)
  end

  @doc "RFC 7591 registration response for a public client."
  @spec client_registration_response(Client.t()) :: map()
  def client_registration_response(%Client{} = client) do
    %{
      "client_id" => client.id,
      "client_name" => client.name,
      "redirect_uris" => client.redirect_uris,
      "token_endpoint_auth_method" => "none",
      "grant_types" => ["authorization_code", "refresh_token"],
      "response_types" => ["code"],
      "client_id_issued_at" => DateTime.to_unix(client.inserted_at)
    }
  end

  @doc """
  True when `uri` is loopback HTTP or an exact allowlisted vendor callback.
  """
  @spec allowed_redirect_uri?(String.t()) :: boolean()
  def allowed_redirect_uri?(uri) when is_binary(uri) do
    not String.contains?(uri, "*") and (loopback_http?(uri) or vendor_exact?(uri))
  end

  def allowed_redirect_uri?(_), do: false

  @doc "True when `requested` matches a registered redirect on `client`."
  @spec redirect_matches_client?(Client.t(), String.t() | nil) :: boolean()
  def redirect_matches_client?(%Client{redirect_uris: uris}, requested)
      when is_binary(requested) do
    Enum.any?(uris, &redirect_uri_match?(&1, requested))
  end

  def redirect_matches_client?(_, _), do: false

  @doc "True when `uri` is loopback HTTP with no fragment or userinfo."
  @spec loopback_http?(String.t()) :: boolean()
  def loopback_http?(uri) when is_binary(uri) do
    case parse_http_uri(uri) do
      {:ok, %URI{scheme: "http", host: host}} -> loopback_host?(host)
      _ -> false
    end
  end

  def loopback_http?(_), do: false

  @doc "Rewrites `scope` to the configured allowlist, or assigns `:invalid_scope`."
  @spec canonicalize_scope(Plug.Conn.t()) :: Plug.Conn.t()
  def canonicalize_scope(%Plug.Conn{} = conn) do
    case parse_scope(request_param(conn, "scope")) do
      {:ok, names} -> put_scopes(conn, names)
      {:error, :invalid_scope} -> Plug.Conn.assign(conn, :oauth_invalid_scope, true)
    end
  end

  @doc "Makes `scopes` the request's `scope`, whatever it asked for."
  @spec put_scopes(Plug.Conn.t(), [String.t()]) :: Plug.Conn.t()
  def put_scopes(%Plug.Conn{} = conn, scopes),
    do: replace_param(conn, "scope", Enum.join(scopes, " "))

  @doc """
  Rewrites loopback `redirect_uri` on authorize/token requests to the
  registered URI so RFC 8252 §7.3 port-agnostic matching works with Boruta.
  """
  @spec canonicalize_redirect_uri(Plug.Conn.t()) :: Plug.Conn.t()
  def canonicalize_redirect_uri(%Plug.Conn{} = conn) do
    redirect_uri = request_param(conn, "redirect_uri")
    client_id = request_param(conn, "client_id")

    case canonical_loopback_redirect(client_id, redirect_uri) do
      {:ok, canonical} when canonical != redirect_uri ->
        conn
        |> replace_param("redirect_uri", canonical)
        |> Plug.Conn.assign(:oauth_original_redirect_uri, redirect_uri)

      _ ->
        conn
    end
  end

  @doc """
  Restores the original (possibly ephemeral-port) redirect URI after authorize.
  """
  @spec restore_redirect_url(String.t(), String.t() | nil) :: String.t()
  def restore_redirect_url(url, nil), do: url

  def restore_redirect_url(url, original) when is_binary(original) do
    uri = URI.parse(url)
    orig = URI.parse(original)

    orig
    |> Map.put(:query, uri.query)
    |> URI.to_string()
  end

  @doc """
  Inserts the development loopback client when it is missing.

  An existing operator-managed record is left unchanged.
  """
  @spec ensure_local_client!() :: Client.t()
  def ensure_local_client! do
    {:ok, client} = Provisioning.ensure_local_client()
    client
  end

  @doc "Public grant types allowed for MCP clients."
  @spec public_grant_types() :: [String.t()]
  def public_grant_types, do: @public_grant_types

  @doc "True when development local-client provisioning is enabled."
  @spec provision_local_client?() :: boolean()
  def provision_local_client? do
    Keyword.get(oauth_env(), :provision_local_client, false) == true
  end

  defp oauth_env do
    Application.fetch_env!(:good_flows, :oauth)
  end

  defp dcr_redirect_allowlist do
    Keyword.get(oauth_env(), :dcr_redirect_allowlist, [])
  end

  defp vendor_exact?(uri) do
    uri in dcr_redirect_allowlist()
  end

  defp parse_http_uri(uri) do
    case URI.parse(uri) do
      %URI{scheme: scheme, host: host, fragment: nil, userinfo: nil} = parsed
      when scheme in ["http", "https"] and is_binary(host) and host != "" ->
        {:ok, parsed}

      _ ->
        :error
    end
  end

  defp loopback_host?(host) when is_binary(host) do
    MapSet.member?(@loopback_hosts, String.downcase(host))
  end

  defp canonical_loopback_redirect(client_id, redirect_uri)
       when is_binary(client_id) and is_binary(redirect_uri) do
    match_registered_loopback(get_client(client_id), redirect_uri)
  end

  defp canonical_loopback_redirect(_, _), do: :error

  defp match_registered_loopback(%Client{redirect_uris: uris}, redirect_uri) do
    Enum.find_value(uris, :error, &matching_loopback(&1, redirect_uri))
  end

  defp match_registered_loopback(_, _), do: :error

  defp matching_loopback(registered, redirect_uri) do
    if loopback_redirect_match?(registered, redirect_uri), do: {:ok, registered}
  end

  defp redirect_uri_match?(registered, requested) do
    loopback_redirect_match?(registered, requested) or registered == requested
  end

  defp loopback_redirect_match?(registered, requested) do
    with {:ok, a} <- parse_loopback(registered),
         {:ok, b} <- parse_loopback(requested) do
      a.scheme == b.scheme and a.host == b.host and a.path == b.path and a.query == b.query and
        a.fragment == b.fragment
    else
      _ -> false
    end
  end

  defp parse_loopback(uri) do
    case parse_http_uri(uri) do
      {:ok, %URI{scheme: "http", host: host, fragment: fragment} = parsed} ->
        if loopback_host?(host) do
          {:ok,
           %{
             scheme: "http",
             host: String.downcase(host),
             path: parsed.path || "/",
             query: parsed.query,
             fragment: fragment
           }}
        else
          :error
        end

      _ ->
        :error
    end
  end

  defp account_slug_from_resource(resource) do
    prefix = issuer() <> "/accounts/"
    suffix = "/mcp"

    slug =
      resource
      |> String.replace_prefix(prefix, "")
      |> String.replace_suffix(suffix, "")

    if slug != resource and slug != "" and account_mcp_url(slug) == resource and
         Account.valid_slug?(slug) do
      {:ok, slug}
    else
      :error
    end
  end

  defp ok_active_account({:ok, account}), do: {:ok, account}
  defp ok_active_account(_), do: :error

  defp bind_client(conn, mode) do
    case request_param(conn, "client_id") do
      id when is_binary(id) and id != "" -> put_bound_client(conn, lookup_client(id, mode))
      _ -> conn
    end
  end

  defp lookup_client(id, :stored) do
    case get_client(id) do
      %Client{} = client -> {:ok, client, identity_basis(client)}
      nil -> {:error, :invalid_client}
    end
  end

  defp lookup_client(id, :resolved), do: resolve_client(id)

  defp put_bound_client(conn, {:ok, client, basis}) do
    conn
    |> Plug.Conn.assign(:oauth_client, client)
    |> Plug.Conn.assign(:oauth_identity_basis, basis)
    |> maybe_rewrite_client_id(client)
  end

  defp put_bound_client(conn, {:error, _}) do
    Plug.Conn.assign(conn, :oauth_invalid_client, true)
  end

  defp maybe_rewrite_client_id(conn, %Client{id: id}) do
    if request_param(conn, "client_id") == id,
      do: conn,
      else: replace_param(conn, "client_id", id)
  end

  defp fetched_param(%{__struct__: _}, _key), do: nil
  defp fetched_param(map, key) when is_map(map), do: Map.get(map, key)
  defp fetched_param(_, _), do: nil

  defp replace_param(conn, key, value) do
    %{
      conn
      | params: put_plain_map(conn.params, key, value),
        query_params: put_plain_map(conn.query_params, key, value),
        body_params: put_plain_map(conn.body_params, key, value)
    }
  end

  defp put_plain_map(%{__struct__: _} = map, _key, _value), do: map
  defp put_plain_map(map, key, value) when is_map(map), do: Map.put(map, key, value)
end
