defmodule Mix.Tasks.Api.VersionCheck do
  @shortdoc "Fails when the API changed and the server version did not rise"

  @moduledoc """
  Compares the OpenAPI document and the minimum CLI version of this checkout
  with those at the commit it branched from, and fails when they differ while
  `GoodFlowsWeb.ApiVersion` did not rise. Changes of wording do not count.

      mix api.version_check

  `GoodFlows.CI.ComparisonCommit` says which commit that is, and
  `GoodFlows.CI.ApiContract` what counts as wording.
  """
  use Mix.Task

  alias GoodFlows.CI.{ApiReader, VersionCheck, Workspace}

  @impl Mix.Task
  def run([]) do
    repo = Path.expand("..")

    result =
      Workspace.with_dir("api-version", fn dir ->
        VersionCheck.run(repo, &ApiReader.read(&1, repo, dir))
      end)

    case result do
      {:ok, message} -> Mix.shell().info(message)
      {:error, message} -> Mix.raise(message)
    end
  end

  def run(_args), do: Mix.raise("usage: mix api.version_check")
end
