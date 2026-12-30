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

  @doc "The scopes in `choice`, when it was signed for the session's `nonce`."
  @spec verify(term(), term()) :: {:ok, [String.t(), ...]} | :error
  def verify(choice, nonce) when is_binary(choice) and is_binary(nonce) do
    case Phoenix.Token.verify(GoodFlowsWeb.Endpoint, @salt, choice, max_age: @max_age_seconds) do
      {:ok, {^nonce, [_ | _] = scopes, _asked}} -> {:ok, scopes}
      _other -> :error
    end
  end

  def verify(_choice, _nonce), do: :error

  @doc "The scopes the client asked for on the screen of `choice`, however old it is."
  @spec asked(term()) :: {:ok, [String.t()]} | :error
  def asked(choice) when is_binary(choice) do
    case Phoenix.Token.verify(GoodFlowsWeb.Endpoint, @salt, choice, max_age: :infinity) do
      {:ok, {_nonce, _scopes, asked}} -> {:ok, asked}
      _other -> :error
    end
  end

  def asked(_choice), do: :error
end
