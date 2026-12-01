defmodule GoodFlows.Oauth.Provisioning do
  @moduledoc """
  Idempotent OAuth scope and client provisioning used by releases and tests.
  """

  import Ecto.Query

  alias Boruta.Ecto.Client
  alias Boruta.Ecto.Scope
  alias GoodFlows.Oauth
  alias GoodFlows.Oauth.TokenResource
  alias GoodFlows.Repo

  @scope_labels %{
    "mcp:read" => "MCP read",
    "mcp:write" => "MCP write"
  }

  @doc "Ensure configured MCP scopes and required application clients exist."
  @spec provision() :: :ok | {:error, String.t()}
  def provision do
    with :ok <- ensure_scopes(),
         :ok <- ensure_introspection_client(),
         :ok <- maybe_ensure_local_client() do
      :ok
    end
  end

  @doc "Insert the development loopback client when it is missing."
  @spec ensure_local_client() :: {:ok, Client.t()} | {:error, String.t()}
  def ensure_local_client do
    _ = ensure_scopes()
    insert_or_keep_local_client()
  end

  @doc "Count unbound OAuth credentials and consents without mutating them."
  @spec resource_binding_report() :: map()
  def resource_binding_report do
    %{
      unbound_codes: count_unbound_tokens("code"),
      unbound_access_tokens: count_unbound_tokens("access_token"),
      unbound_refresh_tokens: count_unbound_refresh(),
      unbound_consents: count_unbound_consents()
    }
  end

  @doc "Revoke unbound credentials. Requires `confirm: true`."
  @spec revoke_unbound(keyword()) :: {:ok, map()} | {:error, String.t()}
  def revoke_unbound(opts \\ []) do
    if Keyword.get(opts, :confirm, false) == true do
      {:ok, do_revoke_unbound()}
    else
      {:error, "pass confirm: true to revoke unbound OAuth credentials"}
    end
  end

  @doc "Stamp unbound credentials with `resource`. Requires `confirm: true`."
  @spec backfill_unbound(String.t(), keyword()) :: {:ok, map()} | {:error, String.t()}
  def backfill_unbound(resource, opts \\ []) when is_binary(resource) do
    cond do
      Keyword.get(opts, :confirm, false) != true ->
        {:error, "pass confirm: true to backfill unbound OAuth credentials"}

      not Oauth.valid_resource?(resource) ->
        {:error, "resource does not match this authorization server"}

      true ->
        {:ok, do_backfill_unbound(resource)}
    end
  end

  defp ensure_scopes do
    Enum.each(Oauth.scopes(), &ensure_scope/1)
    :ok
  end

  defp ensure_scope(name) do
    case Repo.get_by(Scope, name: name) do
      nil ->
        %Scope{}
        |> Scope.changeset(%{name: name, public: true, label: Map.get(@scope_labels, name, name)})
        |> Repo.insert!()

      %Scope{} ->
        :ok
    end
  end

  defp ensure_introspection_client do
    oauth = Application.fetch_env!(:good_flows, :oauth)
    client_id = Keyword.get(oauth, :introspection_client_id)
    secret = Keyword.get(oauth, :introspection_client_secret)

    cond do
      not present?(client_id) or not present?(secret) ->
        :ok

      is_nil(uuid_client(client_id)) ->
        insert_introspection_client(client_id, secret)

      true ->
        keep_introspection_client(uuid_client(client_id), secret)
    end
  end

  defp keep_introspection_client(client, secret) do
    if compatible_introspection_client?(client, secret) do
      :ok
    else
      {:error,
       "introspection client #{client.id} exists but does not match required confidential introspect configuration; not overwriting"}
    end
  end

  defp compatible_introspection_client?(client, secret) do
    client.confidential == true and client.secret == secret and
      "introspect" in List.wrap(client.supported_grant_types) and
      "client_secret_basic" in List.wrap(client.token_endpoint_auth_methods) and
      metadata_role(client) == "introspection"
  end

  defp metadata_role(%Client{metadata: %{"role" => role}}) when is_binary(role), do: role
  defp metadata_role(_), do: nil

  defp insert_introspection_client(client_id, secret) do
    attrs = %{
      id: client_id,
      name: "MCP introspection client",
      secret: secret,
      confidential: true,
      pkce: false,
      public_refresh_token: false,
      public_revoke: false,
      redirect_uris: ["http://127.0.0.1/introspect"],
      authorize_scope: false,
      supported_grant_types: ["introspect"],
      token_endpoint_auth_methods: ["client_secret_basic", "client_secret_post"],
      metadata: %{"identity_basis" => "preregistered", "role" => "introspection"}
    }

    case %Client{} |> Client.create_changeset(attrs) |> Repo.insert() do
      {:ok, _} -> :ok
      {:error, changeset} -> {:error, inspect(changeset.errors)}
    end
  end

  defp maybe_ensure_local_client do
    if Oauth.provision_local_client?() do
      case ensure_local_client() do
        {:ok, _} -> :ok
        {:error, reason} -> {:error, reason}
      end
    else
      :ok
    end
  end

  defp insert_or_keep_local_client do
    attrs = local_client_attrs()

    case Repo.get(Client, Oauth.client_id()) do
      nil ->
        {:ok, %Client{} |> Client.create_changeset(attrs) |> Repo.insert!()}

      %Client{} = client ->
        keep_or_conflict(client, attrs)
    end
  end

  defp keep_or_conflict(client, attrs) do
    if compatible_local_client?(client, attrs) do
      {:ok, client}
    else
      {:error,
       "local OAuth client #{client.id} conflicts with required development metadata; not overwriting"}
    end
  end

  defp compatible_local_client?(client, attrs) do
    client.confidential == false and client.pkce == true and
      client.redirect_uris == attrs.redirect_uris
  end

  defp local_client_attrs do
    %{
      id: Oauth.client_id(),
      name: "Local MCP public client",
      confidential: false,
      pkce: true,
      public_refresh_token: true,
      public_revoke: true,
      redirect_uris: [Oauth.redirect_uri()],
      authorize_scope: false,
      supported_grant_types: Oauth.public_grant_types(),
      metadata: %{"identity_basis" => "shared_loopback"}
    }
  end

  defp do_revoke_unbound do
    now = DateTime.utc_now(:second)

    {codes, _} = expire_unbound_tokens("code", now)
    {access, _} = expire_unbound_tokens("access_token", now)
    {refresh, _} = expire_unbound_refresh(now)
    {consents, _} = delete_unbound_consents()

    %{
      revoked_codes: codes,
      revoked_access_tokens: access,
      revoked_refresh_tokens: refresh,
      deleted_consents: consents
    }
  end

  defp do_backfill_unbound(resource) do
    {codes, _} = stamp_unbound_tokens("code", resource)
    {access, _} = stamp_unbound_tokens("access_token", resource)
    {refresh, _} = stamp_unbound_refresh(resource)
    {consents, _} = stamp_unbound_consents(resource)

    %{
      backfilled_codes: codes,
      backfilled_access_tokens: access,
      backfilled_refresh_tokens: refresh,
      backfilled_consents: consents
    }
  end

  defp count_unbound_tokens(type) do
    Repo.one(
      from t in TokenResource,
        where: t.type == ^type and is_nil(t.resource),
        select: count(t.id)
    )
  end

  defp count_unbound_refresh do
    Repo.one(
      from t in TokenResource,
        where: not is_nil(t.refresh_token) and is_nil(t.resource),
        select: count(t.id)
    )
  end

  defp count_unbound_consents do
    Repo.one(
      from c in "oauth_consents",
        where: is_nil(c.resource) or c.resource == "",
        select: count(c.id)
    )
  end

  defp expire_unbound_tokens(type, now) do
    Repo.update_all(
      from(t in "oauth_tokens",
        where: t.type == ^type and is_nil(t.resource) and is_nil(t.revoked_at)
      ),
      set: [revoked_at: now]
    )
  end

  defp expire_unbound_refresh(now) do
    Repo.update_all(
      from(t in "oauth_tokens",
        where:
          not is_nil(t.refresh_token) and is_nil(t.resource) and
            is_nil(t.refresh_token_revoked_at)
      ),
      set: [refresh_token_revoked_at: now]
    )
  end

  defp delete_unbound_consents do
    Repo.delete_all(
      from c in "oauth_consents",
        where: is_nil(c.resource) or c.resource == ""
    )
  end

  defp stamp_unbound_tokens(type, resource) do
    Repo.update_all(
      from(t in "oauth_tokens", where: t.type == ^type and is_nil(t.resource)),
      set: [resource: resource]
    )
  end

  defp stamp_unbound_refresh(resource) do
    Repo.update_all(
      from(t in "oauth_tokens", where: not is_nil(t.refresh_token) and is_nil(t.resource)),
      set: [resource: resource]
    )
  end

  defp stamp_unbound_consents(resource) do
    Repo.update_all(
      from(c in "oauth_consents", where: is_nil(c.resource) or c.resource == ""),
      set: [resource: resource]
    )
  end

  defp uuid_client(id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} -> Repo.get(Client, uuid)
      :error -> nil
    end
  end

  defp present?(value) when is_binary(value), do: value != ""
  defp present?(_), do: false
end
