defmodule GoodFlows.AccountsFixtures do
  @moduledoc """
  Test helpers for creating users, accounts, and memberships.
  """

  import Ecto.Query

  alias GoodFlows.Accounts
  alias GoodFlows.Accounts.Scope

  def unique_user_email, do: "user#{System.unique_integer()}@example.com"

  # Random, because unique_integer restarts with each run and tests outside the
  # sandbox can leave accounts behind.
  def unique_account_slug,
    do: "account-" <> Base.encode16(:crypto.strong_rand_bytes(8), case: :lower)

  def valid_user_password, do: "hello world!"

  def valid_user_attributes(attrs \\ %{}) do
    Enum.into(attrs, %{
      email: unique_user_email()
    })
  end

  def unconfirmed_user_fixture(attrs \\ %{}) do
    {:ok, user} =
      attrs
      |> valid_user_attributes()
      |> Accounts.register_user(unique_account_slug())

    user
  end

  def user_fixture(attrs \\ %{}) do
    user = unconfirmed_user_fixture(attrs)

    token =
      extract_user_token(fn url ->
        Accounts.deliver_login_instructions(user, url)
      end)

    {:ok, {user, _expired_tokens}} =
      Accounts.login_user_by_magic_link(token)

    user
  end

  @doc "A user whose default account membership has been removed."
  def user_without_accounts_fixture(attrs \\ %{}) do
    user = user_fixture(attrs)
    GoodFlows.Repo.delete_all(from au in Accounts.AccountUser, where: au.user_id == ^user.id)
    user
  end

  def user_scope_fixture do
    user = user_fixture()
    user_scope_fixture(user)
  end

  def user_scope_fixture(user) do
    Scope.for_user(user)
  end

  def set_password(user) do
    {:ok, {user, _expired_tokens}} =
      Accounts.update_user_password(user, %{password: valid_user_password()})

    user
  end

  def extract_user_token(fun) do
    {:ok, captured_email} = fun.(&"[TOKEN]#{&1}[TOKEN]")
    [_, token | _] = String.split(captured_email.text_body, "[TOKEN]")
    token
  end

  def override_token_authenticated_at(token, authenticated_at) when is_binary(token) do
    GoodFlows.Repo.update_all(
      from(t in Accounts.UserToken,
        where: t.token == ^token
      ),
      set: [authenticated_at: authenticated_at]
    )
  end

  def generate_user_magic_link_token(user) do
    {encoded_token, user_token} = Accounts.UserToken.build_email_token(user, "login")
    GoodFlows.Repo.insert!(user_token)
    {encoded_token, user_token.token}
  end

  def offset_user_token(token, amount_to_add, unit) do
    dt = DateTime.add(DateTime.utc_now(:second), amount_to_add, unit)

    GoodFlows.Repo.update_all(
      from(ut in Accounts.UserToken, where: ut.token == ^token),
      set: [inserted_at: dt, authenticated_at: dt]
    )
  end

  def account_fixture(attrs \\ %{}) do
    {:ok, account} =
      attrs
      |> Enum.into(%{name: "Account #{System.unique_integer([:positive])}"})
      |> Accounts.create_account()

    account
  end

  def account_user_fixture(account, user, role \\ :member) do
    {:ok, account_user} = Accounts.create_account_user(account, user, %{role: role})
    account_user
  end

  def api_key_fixture(account_user, attrs \\ %{}) do
    {:ok, {api_key, token}} =
      Accounts.create_api_key(account_user, Enum.into(attrs, %{name: "Test key"}))

    {api_key, token}
  end
end
