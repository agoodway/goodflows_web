defmodule GoodFlows.Oauth.Scopes do
  @moduledoc """
  The scopes Boruta may grant: the ones this release is configured with.

  Boruta's own context reads them from the database once and caches the list
  without an expiry, and a node that joins a cluster copies the cache of the
  nodes already there. A new release would then refuse its new scope for as
  long as that list lived on. Read from the configuration, a scope works on
  every node that runs the release that brings it.
  """

  @behaviour Boruta.Oauth.Scopes

  alias Boruta.Oauth.Scope
  alias GoodFlows.Oauth

  @impl true
  def public, do: Enum.map(Oauth.scopes(), &%Scope{name: &1, label: &1, public: true})
end
