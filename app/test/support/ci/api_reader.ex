defmodule GoodFlows.CI.ApiReader do
  @moduledoc """
  Reads the API of this checkout's working tree or of one of its commits, by
  asking that code for its OpenAPI document and its version route.
  """

  alias GoodFlows.CI.VersionCheck

  @again "run `mix api.version_check` again"

  @script Path.expand("print_api.exs", __DIR__)

  @doc "Reads the API of `source`. `dir` is an empty directory to build a commit in."
  @spec read(:working_tree | {:commit, String.t()}, Path.t(), Path.t()) ::
          {:ok, VersionCheck.api()} | {:error, String.t()}
  def read(:working_tree, _repo, dir),
    do:
      print_api(
        "the working tree",
        File.cwd!(),
        Path.join(dir, "new.json"),
        "Fix the error above in this checkout, then #{@again}."
      )

  def read({:commit, commit}, repo, dir) do
    archive = Path.join(dir, "app.tar")
    checkout = Path.join(dir, "checkout")
    app = Path.join(checkout, "app")
    File.mkdir_p!(checkout)

    with {:ok, _} <- export(commit, repo, archive),
         {:ok, _} <- unpack(archive, checkout),
         {:ok, _} <- dependencies(commit, app),
         {:ok, _} <- copy_build(commit, app) do
      print_api(
        "commit #{commit}",
        app,
        Path.join(dir, "old.json"),
        "The API has to be compared with that commit, so it has to build here. If the error " <>
          "above is in a dependency or the network, fix that and #{@again}. If it is in the " <>
          "commit's own code, rebase onto a commit of the default branch that builds."
      )
    end
  end

  defp export(commit, repo, archive) do
    run(
      "read commit #{commit}",
      "git",
      ["-C", repo, "archive", "-o", archive, commit, "app"],
      "Check that this checkout has the commit and its app directory (`git fetch origin` gets " <>
        "a missing commit) and that the disk is not full, then #{@again}."
    )
  end

  defp unpack(archive, checkout) do
    run(
      "unpack #{archive}",
      "tar",
      ["-xf", archive, "-C", checkout],
      "Check that the disk is not full, then #{@again}."
    )
  end

  # This checkout's dependencies, or a copy to update when the commit locks
  # others. They belong in `deps`: the build links to files there.
  defp dependencies(commit, app) do
    deps = Path.join(app, "deps")

    if File.read(Path.join(app, "mix.lock")) == File.read("mix.lock") do
      File.ln_s!(Path.expand(Mix.Project.deps_path()), deps)
      {:ok, deps}
    else
      from = Path.expand(Mix.Project.deps_path())

      with {:ok, _} <- copy("dependencies", commit, from, [from <> "/."], deps) do
        run(
          "get the dependencies of commit #{commit}",
          "mix",
          ["deps.get"],
          "The commit's mix.lock differs from this checkout's. Check that this machine can " <>
            "reach hex.pm and github.com, then #{@again}.",
          cd: app
        )
      end
    end
  end

  # Compiled dependencies only. The app itself compiles from nothing, so no
  # module of this checkout can stand in for one of the commit.
  defp copy_build(commit, app) do
    lib = Path.join([app, "_build", to_string(Mix.env()), "lib"])
    File.mkdir_p!(lib)

    from = Path.join(Mix.Project.build_path(), "lib")

    dependencies =
      from
      |> Path.join("*")
      |> Path.wildcard()
      |> Enum.reject(&(Path.basename(&1) == to_string(Mix.Project.config()[:app])))

    copy("compiled dependencies", commit, from, dependencies, lib)
  end

  defp copy(what, commit, from, sources, to) do
    run(
      "copy this checkout's #{what} to build commit #{commit}",
      "cp",
      ["-a" | sources] ++ [to],
      "Check that the disk is not full and that everything in #{from} is readable, " <>
        "then #{@again}."
    )
  end

  defp print_api(what, app, output, next_step) do
    args = ["run", "--no-start", @script, output]

    with {:ok, _} <- run("read the API of #{what}", "mix", args, next_step, cd: app) do
      %{"document" => document, "minimum_cli_version" => minimum} =
        output |> File.read!() |> Jason.decode!()

      {:ok, %{document: document, minimum_cli_version: minimum}}
    end
  end

  defp run(purpose, command, args, next_step, opts \\ []) do
    # The caller's build and dependency paths are for its own checkout.
    env = [{"MIX_ENV", to_string(Mix.env())}, {"MIX_BUILD_PATH", nil}, {"MIX_DEPS_PATH", nil}]

    case System.cmd(command, args, Keyword.merge(opts, env: env, stderr_to_stdout: true)) do
      {output, 0} ->
        {:ok, output}

      {output, status} ->
        {:error,
         "Could not #{purpose}: #{command} exited #{status}.\n#{String.trim(output)}\n\n#{next_step}"}
    end
  end
end
