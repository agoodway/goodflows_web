defmodule GoodFlows.CI.ComparisonCommit do
  @moduledoc """
  The commit the API version check compares a checkout with: its merge base
  with origin's default branch.

  On that branch itself, a clean checkout of a merge commit is compared with
  its first parent, and any other commit with nothing: a fast-forward lands
  commits that already passed together on their own branch.
  """

  @doc "The commit to compare the checkout at `repo` with."
  @spec find(Path.t()) :: {:ok, String.t()} | :nothing_to_compare | {:error, String.t()}
  def find(repo) do
    with {:ok, branch} <- default_branch(repo),
         {:ok, head} <- git(repo, ~w(rev-parse --verify HEAD^{commit})),
         {:ok, base} <- merge_base(repo, branch),
         {:ok, changes} <- git(repo, ~w(status --porcelain)) do
      if base == head and changes == "",
        do: first_parent(repo, head),
        else: readable(repo, base)
    end
  end

  defp default_branch(repo) do
    with {:error, _} <- git(repo, ~w(symbolic-ref --quiet refs/remotes/origin/HEAD)) do
      {:error,
       "This checkout does not know origin's default branch, so there is nothing to compare " <>
         "the API with. Run: git fetch origin && git remote set-head origin --auto"}
    end
  end

  defp merge_base(repo, branch) do
    with {:error, output} <- git(repo, ["merge-base", "HEAD", branch]) do
      {:error,
       "Found no merge base of HEAD and #{branch}, so there is nothing to compare the API " <>
         "with. #{fetch_history()} #{output}"}
    end
  end

  # From the commit object: in a shallow clone, `git log` hides the parents of
  # the oldest commit, and a merge commit there would look like any other.
  defp first_parent(repo, commit) do
    with {:ok, object} <- git(repo, ["cat-file", "commit", commit]) do
      [headers | _message] = String.split(object, "\n\n", parts: 2)

      case Regex.scan(~r/^parent ([0-9a-f]+)$/m, headers, capture: :all_but_first) do
        [[parent], _second | _more] -> readable(repo, parent)
        _not_a_merge -> :nothing_to_compare
      end
    end
  end

  defp readable(repo, commit) do
    case git(repo, ["cat-file", "-e", commit <> "^{commit}"]) do
      {:ok, _} ->
        {:ok, commit}

      {:error, _} ->
        {:error,
         "Cannot read commit #{commit}, which the API has to be compared with. #{fetch_history()}"}
    end
  end

  defp fetch_history,
    do: "In a shallow clone, run: git fetch --unshallow origin. Otherwise run: git fetch origin."

  # Without optional locks, so `status` does not get in the way of another git.
  defp git(repo, args) do
    case System.cmd("git", ["--no-optional-locks", "-C", repo | args], stderr_to_stdout: true) do
      {output, 0} -> {:ok, String.trim(output)}
      {output, _status} -> {:error, String.trim(output)}
    end
  end
end
