defmodule GoodFlows.MCP.Scope do
  @moduledoc """
  Who an MCP request acts for: the user behind the token, the account in the
  URL, and the OAuth scopes the token was granted. For a service identity,
  `service` is the grant it acts under (`GoodFlows.ServiceAccounts.Access`),
  and `scopes` is only the union of that grant's live project scopes: each
  project is checked on its own.

  `GoodFlowsWeb.MCP.AuthPlug` builds one for every request and Arbor hands it
  to tool handlers as the application context; `current/0` reads it there.
  """

  alias Arbor.MCP.Server.Context
  alias GoodFlows.Accounts.{Account, User}

  @enforce_keys [:user, :account]
  defstruct [:user, :account, scopes: [], service: nil]

  @type t :: %__MODULE__{
          user: User.t(),
          account: Account.t(),
          scopes: [String.t()],
          service: GoodFlows.ServiceAccounts.Access.t() | nil
        }

  @doc "The scope of the request being handled, or `nil` outside one."
  @spec current() :: t() | nil
  def current do
    case Context.current() do
      %{application_context: %__MODULE__{} = scope} -> scope
      _other -> nil
    end
  end
end
