defmodule GoodFlowsWeb.MinimumCliVersion do
  @moduledoc """
  The oldest goodflows CLI release this server supports. That release and
  every newer one work: the server neither refuses, nor answers in a way that
  release misreads, any server command it has.

  Raise it only in a change that stops supporting the current minimum, and
  lower it only to a release shown to be supported. Either way
  `GoodFlowsWeb.ApiVersion` rises too, and `goodflows/review-policy.toml`
  sends the change to a person. `mix minimum_cli.check` runs this release
  against the server. The server never refuses an older CLI.
  """

  @version "0.17.0"

  @doc "The minimum CLI release, `MAJOR.MINOR.PATCH`."
  @spec current() :: String.t()
  def current, do: @version
end
