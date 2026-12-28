defmodule GoodFlows.CI.MinimumCliCheckTest do
  # Runs the real `mix minimum_cli.check`, with its own server and database,
  # and a stand-in for the released CLI. The `minimum-cli` job runs it with
  # the real release.
  use ExUnit.Case, async: true

  alias GoodFlows.CI.CliRelease
  alias GoodFlows.{MixCommand, ReleaseServer}
  alias GoodFlowsWeb.MinimumCliVersion
  alias Mix.Tasks.MinimumCli.Check

  @moduletag :tmp_dir

  # Reads ~/.env, as the real CLI can. Then it says which server it has and what
  # that server answers to its key, as the reason the first command failed.
  @cli ~S"""
  #!/usr/bin/env bash
  if [[ $1 == --version ]]; then echo "goodflows VERSION"; exit; fi
  if [[ -f $HOME/.env ]]; then source "$HOME/.env"; fi
  echo "url=$GOODFLOWS_URL"
  curl -sS -H "Authorization: Bearer $GOODFLOWS_API_KEY" "$GOODFLOWS_URL/api/v1/projects"
  exit 2
  """

  @tag :slow
  test "fails when a command fails, on its own server and never the caller's", ctx do
    version = MinimumCliVersion.current()
    releases = ReleaseServer.start!()
    caller = ReleaseServer.start!()
    cli = String.replace(@cli, "VERSION", version)
    ReleaseServer.publish(releases, ctx.tmp_dir, version, cli)

    decoys = %{
      "GOODFLOWS_URL" => caller.url,
      "GOODFLOWS_API_KEY" => "sk_decoy"
    }

    home = Path.join(ctx.tmp_dir, "home")
    File.mkdir_p!(home)
    File.write!(Path.join(home, ".env"), for({k, v} <- decoys, do: "#{k}=#{v}\n"))

    assert {:error, message} = check(releases, Map.put(decoys, "HOME", home))
    assert message =~ "exited 1"
    assert message =~ "goodflows #{version}, the minimum supported CLI, does not work"
    assert message =~ "uploading a run failed: `goodflows run` exited 2"

    [url] = Regex.run(~r/url=(.*)/, message, capture: :all_but_first)
    assert url =~ ~r"\Ahttp://127\.0\.0\.1:\d+\z"
    refute url == decoys["GOODFLOWS_URL"]
    assert message =~ ~s("slug":"minimum-cli")
    assert ReleaseServer.take_requests(caller) == []

    archive = "/v#{version}/#{CliRelease.archive_name(version)}"
    assert ReleaseServer.take_requests(releases) == [archive, archive <> ".sha256"]
  end

  @tag :slow
  test "fails when the minimum release cannot be fetched", _ctx do
    releases = ReleaseServer.start!()
    assert {:error, message} = check(releases, %{})
    assert message =~ "exited 1"
    assert message =~ "Could not get the goodflows #{MinimumCliVersion.current()} release"
    assert message =~ "answered 404"
  end

  test "names the version route when it does not report a minimum" do
    server = ReleaseServer.start!()

    assert {:error, message} = Check.minimum_version(server.url)
    assert message =~ "GET /api/v1/version answered 404 and not 200. Fix that route"
    assert message =~ "run `mix minimum_cli.check` again"
    refute message =~ "Not Found"

    ReleaseServer.update_files(server, fn _files -> %{"version" => "another answer"} end)
    assert {:error, message} = Check.minimum_version(server.url)
    assert message =~ "GET /api/v1/version answered 200 without data.minimum_cli_version"
    refute message =~ "another answer"
  end

  test "a check that runs out of time names its step and what to do" do
    message = Check.timeout_message("uploading a run")
    assert message =~ "did not finish within 8 minutes. It was uploading a run."
    assert message =~ "Run `mix minimum_cli.check` again"
  end

  defp check(releases, env),
    do: MixCommand.run(["minimum_cli.check", "--releases", releases.url], env: env)
end
