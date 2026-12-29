defmodule GoodFlows.CI.VersionCheck do
  @moduledoc """
  Decides whether a checkout changed the API without raising the server
  version. `mix api.version_check` runs it.
  """

  alias GoodFlows.CI.{ApiContract, ComparisonCommit}

  @shown_changes 20

  @typedoc """
  An OpenAPI document and the minimum CLI version of the server it came from,
  nil for a server without the version route.
  """
  @type api :: %{document: map(), minimum_cli_version: String.t() | nil}

  @doc """
  Checks the checkout at `repo`. `read_api` returns the API of its working
  tree or of one of its commits.
  """
  @spec run(Path.t(), (:working_tree | {:commit, String.t()} ->
                         {:ok, api()} | {:error, String.t()})) ::
          {:ok, String.t()} | {:error, String.t()}
  def run(repo, read_api) do
    with {:ok, commit} <- ComparisonCommit.find(repo),
         {:ok, old} <- read_api.({:commit, commit}),
         {:ok, new} <- read_api.(:working_tree) do
      compare(old, new, "commit " <> String.slice(commit, 0, 12))
    else
      :nothing_to_compare ->
        {:ok, "HEAD is a commit of origin's default branch and not a merge: nothing to compare."}

      {:error, message} ->
        {:error, message}
    end
  end

  defp compare(old, new, base) do
    changes = api_changes(old, new) ++ minimum_changes(old, new)
    from = old.document["info"]["version"]
    to = new.document["info"]["version"]

    cond do
      changes == [] ->
        {:ok, "The API is the same as at #{base}. The server version is #{to}."}

      Version.compare(to, from) == :gt ->
        {:ok, "The API changed since #{base}, and the server version rose from #{from} to #{to}."}

      true ->
        {:error, refusal(changes, base, from, to)}
    end
  end

  defp api_changes(old, new),
    do: ApiContract.differences(ApiContract.new(old.document), ApiContract.new(new.document))

  defp minimum_changes(%{minimum_cli_version: same}, %{minimum_cli_version: same}), do: []

  defp minimum_changes(old, new) do
    [
      "minimum CLI version changed from #{old.minimum_cli_version || "none"} " <>
        "to #{new.minimum_cli_version || "none"}"
    ]
  end

  defp refusal(changes, base, from, to) do
    {shown, rest} = Enum.split(changes, @shown_changes)
    more = if rest == [], do: [], else: ["and #{length(rest)} more"]
    version = if from == to, do: "stayed at #{to}", else: "went from #{from} to #{to}"

    """
    The API changed since #{base} while the server version #{version}:

    #{Enum.map_join(shown ++ more, "\n", &("  - " <> &1))}

    Raise the version in app/lib/good_flows_web/api_version.ex above #{from}. For an addition or \
    a lower minimum CLI version, raise the middle number and set the last to 0. For a breaking \
    change or a higher minimum CLI version, raise the first number and set the others to 0.\
    """
  end
end
