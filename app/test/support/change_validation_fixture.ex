defmodule GoodFlows.ChangeValidationFixture do
  @moduledoc """
  The fixture of the add-server-change-validation agreement and speed
  checks (its D14 and D28): this repository's `goodflows/specs/**/spec.md`
  and `goodflows/changes/add-change-states/` as of commit 5b5e2a6, copied
  under `test/support/fixtures/change_validation/5b5e2a6/`.

  `change/2` converts the change to `goodflows-change/2` (its `status`
  line removed), replaces its id everywhere with the given one, and
  applies one of the edits the qa-scenarios table names.
  """

  @root Path.expand("fixtures/change_validation/5b5e2a6", __DIR__)
  @change Path.join(@root, "goodflows/changes/add-change-states")
  @commit "5b5e2a6"

  @doc "The fixture's commit, as uploaded."
  def commit, do: @commit

  @doc "Every spec file of the fixture, path to text."
  def specs do
    @root
    |> Path.join("goodflows/specs/**/spec.md")
    |> Path.wildcard()
    |> Map.new(&{Path.relative_to(&1, @root), File.read!(&1)})
  end

  @doc "The fixture change's files under `id`, with `edit` applied."
  def change(id, edit \\ :none) do
    @change
    |> Path.join("**/*.md")
    |> Path.wildcard()
    |> Map.new(fn path ->
      text = path |> File.read!() |> String.replace("add-change-states", id)
      {Path.relative_to(path, @change), text}
    end)
    |> Map.update!("change.md", fn text ->
      text
      |> String.replace("format: goodflows-change/1\n", "format: goodflows-change/2\n")
      |> String.replace("status: approved\n", "")
    end)
    |> apply_edit(edit)
  end

  @doc "A push body of `files`."
  def push_body(files, base \\ 0),
    do: %{
      "files" => files,
      "source" => %{"commit" => nil, "branch" => nil, "dirty" => false},
      "base_version" => base
    }

  defp apply_edit(files, :none), do: files

  defp apply_edit(files, :uncovered) do
    replace(
      files,
      "specs/stored-changes/spec.md",
      "## ADDED Requirements\n\n",
      "## ADDED Requirements\n\n### Requirement: Nobody covers this\nRefs: G1\n" <>
        "The server SHALL do one more thing.\n\n"
    )
  end

  defp apply_edit(files, :uncited) do
    replace(
      files,
      "change.md",
      "\nlinks:",
      "\n  - {id: D99, question: Is this cited?, answer: No, by: user, why: To fail}\nlinks:"
    )
  end

  defp apply_edit(files, :cover) do
    replace(
      files,
      "qa-scenarios.md",
      "    covers:\n",
      "    covers:\n      - capability: \"stored-changes\"\n" <>
        "        requirement: \"No such requirement anywhere\"\n        implied: true\n"
    )
  end

  defp apply_edit(files, :nowhy) do
    replace(
      files,
      "change.md",
      "    why: \"Accepted recommendation (Q1): one route that both creates and pushes",
      "    whyless: \"Accepted recommendation (Q1): one route that both creates and pushes"
    )
    |> then(fn files ->
      Map.update!(
        files,
        "change.md",
        &String.replace(&1, ~r/\n    whyless: [^\n]*/, "", global: false)
      )
    end)
  end

  defp apply_edit(files, {:replace, path, from, to}), do: replace(files, path, from, to)

  defp replace(files, path, from, to) do
    text = Map.fetch!(files, path)

    if not String.contains?(text, from),
      do: raise("fixture edit: #{inspect(from)} not in #{path}")

    Map.put(files, path, String.replace(text, from, to, global: false))
  end
end
