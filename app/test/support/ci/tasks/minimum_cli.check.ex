defmodule Mix.Tasks.MinimumCli.Check do
  @shortdoc "Runs the minimum supported goodflows CLI against this server"

  @moduledoc """
  Runs the released goodflows CLI that `GET /api/v1/version` names as the
  minimum against a server of this checkout, and fails when a command it has
  to support fails or the server does not hold its result.

      mix minimum_cli.check [--releases URL]

  `--releases` names another place to download the release from, such as a
  stand-in in a test. Nothing from there is kept.

  The server listens on loopback with a database and a key of its own. The
  check never uses the caller's `GOODFLOWS_URL`, `GOODFLOWS_API_KEY` or
  `~/.env`. It needs PostgreSQL, and GitHub the first time it runs a release.
  See `GoodFlows.CI.CliWalkthrough` for the commands.
  """
  use Mix.Task

  alias GoodFlows.CI.{CheckServer, CliRelease, CliWalkthrough, Workspace}

  @deadline to_timeout(minute: 8)

  @requirements ["app.config"]

  @impl Mix.Task
  def run(args) do
    releases = releases(args)
    {:ok, step} = Agent.start_link(fn -> "starting the server" end)

    # Each command and request has a timeout of its own. This one covers
    # everything else, such as a server that never starts.
    {:ok, _timer} = :timer.apply_after(@deadline, __MODULE__, :give_up, [step])

    result =
      Workspace.with_dir("minimum-cli", fn dir ->
        CheckServer.run(&check(&1, dir, releases, step))
      end)

    case result do
      {:ok, version} -> Mix.shell().info("goodflows #{version} works with this server.")
      {:error, message} -> Mix.raise(message)
    end
  end

  defp releases(args) do
    case OptionParser.parse(args, strict: [releases: :string]) do
      {opts, [], []} -> opts[:releases]
      _other -> Mix.raise("usage: mix minimum_cli.check [--releases URL]")
    end
  end

  defp check(server, dir, releases, step) do
    cli_dir = Path.join(dir, "cli")
    work_dir = Path.join(dir, "work")
    Enum.each([cli_dir, work_dir], &File.mkdir_p!/1)

    result =
      with {:ok, version} <- minimum_version(server.url),
           :ok <- note(step, "getting the goodflows #{version} release"),
           {:ok, cli} <- CliRelease.fetch(version, cli_dir, release_options(releases, dir)),
           :ok <- walk(cli, server, work_dir, version, step),
           do: {:ok, version}

    note(step, "stopping the server")
    result
  end

  @doc "The minimum CLI version that the server at `url` reports."
  @spec minimum_version(String.t()) :: {:ok, String.t()} | {:error, String.t()}
  def minimum_version(url) do
    case Req.get(url <> "/api/v1/version") do
      {:ok, %{status: 200, body: %{"data" => %{"minimum_cli_version" => version}}}} ->
        {:ok, version}

      {:ok, %{status: 200}} ->
        {:error, version_error("answered 200 without data.minimum_cli_version")}

      {:ok, %{status: status}} ->
        {:error, version_error("answered #{status} and not 200")}

      {:error, error} ->
        {:error, version_error("failed: #{Exception.message(error)}")}
    end
  end

  defp version_error(problem) do
    "Could not read the minimum CLI version from the check's own server: GET /api/v1/version " <>
      "#{problem}. Fix that route, which is in " <>
      "app/lib/good_flows_web/controllers/api/v1/version_controller.ex, then run " <>
      "`mix minimum_cli.check` again."
  end

  defp release_options(nil, _dir),
    do: [cache: Path.join([Mix.Project.build_path(), "ci", "goodflows-releases"])]

  defp release_options(url, dir), do: [from: url, cache: Path.join(dir, "releases")]

  defp note(step, name), do: Agent.update(step, fn _ -> name end)

  defp walk(cli, server, dir, version, step) do
    with {:error, reason} <- CliWalkthrough.run(cli, server, dir, &note(step, &1)) do
      {:error,
       "goodflows #{version}, the minimum supported CLI, does not work with this server: " <>
         "#{reason}\n\nFix the server. To stop supporting goodflows #{version} instead, raise " <>
         "the version in app/lib/good_flows_web/minimum_cli_version.ex, which needs a person's " <>
         "review and a new major server version."}
    end
  end

  @doc "Stops the whole check, which has run out of time. `step` holds what it was doing."
  @spec give_up(Agent.agent()) :: no_return()
  def give_up(step) do
    step |> Agent.get(& &1) |> timeout_message() |> Mix.shell().error()
    System.halt(1)
  end

  @doc "What the check says when it runs out of time while `step`."
  @spec timeout_message(String.t()) :: String.t()
  def timeout_message(step) do
    "The minimum CLI check did not finish within 8 minutes. It was #{step}. Run " <>
      "`mix minimum_cli.check` again. If it stops there again, look at why that step hangs: " <>
      "PostgreSQL and the server's log for the server, the network for the release, and the " <>
      "server's answer to that command for any other step."
  end
end
