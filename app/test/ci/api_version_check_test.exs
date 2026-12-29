defmodule GoodFlows.CI.ApiVersionCheckTest do
  # Runs the real `mix api.version_check` in a small Phoenix app, which
  # compiles in a second where this one takes far longer.
  use ExUnit.Case, async: true

  alias GoodFlows.MixCommand

  @moduletag :slow
  @moduletag :tmp_dir

  # What the small app depends on, compiled by this checkout already.
  @dependencies ~w(jason mime phoenix phoenix_pubsub phoenix_template plug plug_crypto telemetry
                   websock websock_adapter)

  setup %{tmp_dir: tmp} do
    # Each holds a copy of the compiled dependencies.
    on_exit(fn -> File.rm_rf!(tmp) end)
    repo = Path.join(tmp, "repo")
    app = Path.join(repo, "app")

    for {from, to} <- [
          {Mix.Project.deps_path(), "deps"},
          {Path.join(Mix.Project.build_path(), "lib"), "_build/test/lib"}
        ] do
      File.mkdir_p!(Path.join(app, to))
      sources = for name <- @dependencies, do: Path.join(from, name)
      {_, 0} = System.cmd("cp", ["-a" | sources] ++ [Path.join(app, to)])
    end

    File.cp!("mix.lock", Path.join(app, "mix.lock"))
    write(app, ".gitignore", "/deps\n/_build\n")
    write(app, "mix.exs", mix_exs())
    write(app, "config/config.exs", config())
    write(app, "lib/endpoint.ex", endpoint())
    write(app, "lib/router.ex", router())
    write(app, "lib/api.ex", api("1.1.0", ["id"], "0.16.0"))
    git(repo, ~w(init --quiet))
    %{repo: repo, app: app}
  end

  test "compares the commit's own API and minimum with the working tree's", ctx do
    commit = commit(ctx.repo)
    write(ctx.app, "lib/api.ex", api("1.1.0", ["id", "nickname"], "0.17.0"))

    assert {:error, message} = check(ctx)
    assert message =~ "exited 1"
    assert message =~ "The API changed since commit #{String.slice(commit, 0, 12)}"
    assert message =~ "the server version stayed at 1.1.0"
    assert message =~ "nickname added"
    assert message =~ "minimum CLI version changed from 0.16.0 to 0.17.0"
  end

  test "says what to do when the working tree does not build", ctx do
    commit(ctx.repo)
    write(ctx.app, "lib/api.ex", "raise \"broken here\"\n")

    assert {:error, message} = check(ctx)
    assert message =~ "Could not read the API of the working tree: mix exited 1."
    assert message =~ "broken here"
    assert message =~ "Fix the error above in this checkout, then run `mix api.version_check`"
  end

  test "says what to do when the comparison commit does not build", ctx do
    write(ctx.app, "lib/api.ex", "raise \"broken there\"\n")
    commit = commit(ctx.repo)
    write(ctx.app, "lib/api.ex", api("1.2.0", ["id"], "0.17.0"))

    assert {:error, message} = check(ctx)
    assert message =~ "Could not read the API of commit #{commit}: mix exited 1."
    assert message =~ "broken there"
    assert message =~ "rebase onto a commit of the default branch that builds"
  end

  test "says what to do when the commit's dependencies cannot be fetched", ctx do
    missing = "{:missing, git: \"file://#{ctx.tmp_dir}/missing\"},"
    write(ctx.app, "mix.exs", String.replace(mix_exs(), "{:jason", missing <> "{:jason"))
    lock = File.read!("mix.lock")
    write(ctx.app, "mix.lock", lock <> "\n")
    commit = commit(ctx.repo)
    write(ctx.app, "mix.exs", mix_exs())
    write(ctx.app, "mix.lock", lock)

    assert {:error, message} = check(ctx)
    assert message =~ "Could not get the dependencies of commit #{commit}: mix exited"
    assert message =~ "Check that this machine can reach hex.pm and github.com"
  end

  test "says what to do when the commit has no app", ctx do
    commit = commit(ctx.repo, ~w(--allow-empty))

    assert {:error, message} = check(ctx)
    assert message =~ "Could not read commit #{commit}: git exited"
    assert message =~ "Check that this checkout has the commit and its app directory"
  end

  test "says what to do when the dependencies cannot be copied", ctx do
    bin = Path.join(ctx.tmp_dir, "bin")
    write(bin, "cp", "#!/bin/sh\necho No space left on device >&2\nexit 1\n")
    File.chmod!(Path.join(bin, "cp"), 0o755)
    env = %{"PATH" => bin <> ":" <> System.fetch_env!("PATH")}
    commit = commit(ctx.repo)
    write(ctx.app, "lib/api.ex", api("1.2.0", ["id"], "0.17.0"))

    copy_fails = fn what, from ->
      assert {:error, message} = check(ctx, env)

      assert message =~
               "Could not copy this checkout's #{what} to build commit #{commit}: cp exited 1."

      assert message =~ "No space left on device"

      assert message =~
               "the disk is not full and that everything in #{ctx.app}/#{from} is readable"

      assert message =~ "run `mix api.version_check` again"
    end

    copy_fails.("compiled dependencies", "_build/test/lib")

    # Another lock file than the commit's needs a copy of the sources too.
    write(ctx.app, "mix.lock", File.read!("mix.lock") <> "\n")
    copy_fails.("dependencies", "deps")
  end

  # The check's own modules come from this checkout's build.
  defp check(ctx, env \\ %{}) do
    MixCommand.run(["api.version_check"],
      cd: ctx.app,
      env: env,
      code_paths: for(app <- [:good_flows, :jason], do: Application.app_dir(app, "ebin"))
    )
  end

  # Commits what is staged with `options`, or everything, on origin's default branch.
  defp commit(repo, options \\ []) do
    if options == [], do: git(repo, ~w(add --all))
    git(repo, ["commit", "--quiet", "-m", "start" | options])
    git(repo, ~w(update-ref refs/remotes/origin/main HEAD))
    git(repo, ~w(symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main))
    repo |> git(~w(rev-parse HEAD)) |> String.trim()
  end

  defp git(dir, args) do
    identity = ~w(-c user.name=test -c user.email=test@example.com -c commit.gpgsign=false)
    {output, status} = System.cmd("git", identity ++ args, cd: dir, stderr_to_stdout: true)
    assert status == 0, "git #{Enum.join(args, " ")}: #{output}"
    output
  end

  defp write(app, path, text) do
    path = Path.join(app, path)
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, text)
  end

  defp mix_exs do
    """
    defmodule Small.MixProject do
      use Mix.Project

      def project, do: [app: :small, version: "0.1.0", deps: deps()]
      def application, do: [extra_applications: [:logger]]
      defp deps, do: [{:jason, "~> 1.2"}, {:phoenix, "~> 1.8"}]
    end
    """
  end

  # Phoenix refuses to start with other settings than it was compiled with.
  defp config do
    """
    import Config
    config :phoenix, json_library: Jason, plug_init_mode: :runtime
    config :small, GoodFlowsWeb.Endpoint, []
    """
  end

  defp endpoint do
    """
    defmodule GoodFlowsWeb.Endpoint do
      use Phoenix.Endpoint, otp_app: :small
      plug GoodFlowsWeb.Router
    end
    """
  end

  defp router do
    """
    defmodule GoodFlowsWeb.Router do
      use Phoenix.Router
      get "/api/v1/openapi", GoodFlowsWeb.Api, :openapi
      get "/api/v1/version", GoodFlowsWeb.Api, :version
    end
    """
  end

  defp api(version, fields, minimum) do
    schema = %{"properties" => Map.new(fields, &{&1, %{"type" => "string"}})}
    response = %{"content" => %{"application/json" => %{"schema" => schema}}}

    answers = %{
      openapi: %{
        "info" => %{"version" => version},
        "paths" => %{"/api/v1/me" => %{"get" => %{"responses" => %{"200" => response}}}}
      },
      version: %{"data" => %{"minimum_cli_version" => minimum}}
    }

    """
    defmodule GoodFlowsWeb.Api do
      @answers #{inspect(answers, limit: :infinity)}
      def init(name), do: name
      def call(conn, name), do: Plug.Conn.send_resp(conn, 200, Jason.encode!(@answers[name]))
    end
    """
  end
end
