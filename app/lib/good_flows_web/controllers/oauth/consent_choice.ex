defmodule GoodFlowsWeb.Oauth.ConsentChoice do
  @moduledoc """
  What a member allowed on the consent screen, signed for the way back to
  the authorize endpoint.

  A LiveView cannot write the session, so `GoodFlowsWeb.Oauth.ConsentLive`
  sends the granted scopes through the browser. They are signed together with
  the one-time nonce the session holds for that screen, so
  `GoodFlowsWeb.Oauth.AuthorizeController` issues a code only for a choice
  made on it, and only with the scopes chosen there. The scopes the client
  asked for are signed too, to show the same screen again when the choice no
  longer counts.

  A choice to connect a service identity (`sign_service/4`) also carries the
  identity, the scopes chosen per project, and the client, resource and
  person it was made for, so the authorize endpoint issues it for that
  request alone.
  """

  @salt "oauth consent choice"
  # The browser returns at once; this only bounds a link kept from its history.
  @max_age_seconds 300

  @doc """
  Signs the granted `scopes` for the consent screen `nonce` belongs to, where
  the client `asked` for its scopes.
  """
  @spec sign(String.t() | nil, [String.t(), ...], [String.t()]) :: String.t()
  def sign(nonce, [_ | _] = scopes, asked),
    do: Phoenix.Token.sign(GoodFlowsWeb.Endpoint, @salt, {nonce, scopes, asked})

  @doc """
  Signs a choice to connect a service identity: `binding` holds
  `"service"`, `"projects"` (`%{project_id => scopes}`), `"client_id"`,
  `"resource"` and `"user_id"`, and `scopes` is the union of the projects'.
  """
  @spec sign_service(String.t() | nil, [String.t(), ...], [String.t()], map()) :: String.t()
  def sign_service(nonce, [_ | _] = scopes, asked, %{} = binding),
    do: Phoenix.Token.sign(GoodFlowsWeb.Endpoint, @salt, {nonce, scopes, asked, binding})

  @doc """
  The scopes in `choice`, when it was signed for the session's `nonce`,
  with the service binding of a service choice, else nil.
  """
  @spec verify(term(), term()) :: {:ok, [String.t(), ...], map() | nil} | :error
  def verify(choice, nonce) when is_binary(choice) and is_binary(nonce) do
    case Phoenix.Token.verify(GoodFlowsWeb.Endpoint, @salt, choice, max_age: @max_age_seconds) do
      {:ok, {^nonce, [_ | _] = scopes, _asked}} -> {:ok, scopes, nil}
      {:ok, {^nonce, [_ | _] = scopes, _asked, %{} = binding}} -> {:ok, scopes, binding}
      _other -> :error
    end
  end

  def verify(_choice, _nonce), do: :error

  @doc "The scopes the client asked for on the screen of `choice`, however old it is."
  @spec asked(term()) :: {:ok, [String.t()]} | :error
  def asked(choice) when is_binary(choice) do
    case Phoenix.Token.verify(GoodFlowsWeb.Endpoint, @salt, choice, max_age: :infinity) do
      {:ok, {_nonce, _scopes, asked}} -> {:ok, asked}
      {:ok, {_nonce, _scopes, asked, _binding}} -> {:ok, asked}
      _other -> :error
    end
  end

  def asked(_choice), do: :error
end
