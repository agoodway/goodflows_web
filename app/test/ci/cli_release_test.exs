defmodule GoodFlows.CI.CliReleaseTest do
  use ExUnit.Case, async: true

  alias GoodFlows.CI.CliRelease
  alias GoodFlows.ReleaseServer

  @moduletag :tmp_dir

  setup %{tmp_dir: dir} do
    server = ReleaseServer.start!()
    ReleaseServer.publish(server, dir, "0.17.0", "#!/bin/sh\necho goodflows 0.17.0\n")

    %{
      cache: Path.join(dir, "cache"),
      server: server,
      from: server.url
    }
  end

  test "downloads a release, checks it and unpacks its CLI", ctx do
    assert {:ok, cli} = fetch(ctx, "0.17.0")
    assert {"goodflows 0.17.0\n", 0} = System.cmd(cli, ["--version"])
  end

  test "names a release that does not exist", ctx do
    assert {:error, message} = fetch(ctx, "0.99.0")
    assert message =~ "goodflows 0.99.0"
    assert message =~ "answered 404"
    assert message =~ "Check that the version in app/lib/good_flows_web/minimum_cli_version.ex"
  end

  test "names a release when the server cannot be reached", ctx do
    assert {:error, message} = fetch(%{ctx | from: "http://127.0.0.1:1"}, "0.17.0")
    assert message =~ "goodflows 0.17.0"
    assert message =~ "Check that this machine can reach 127.0.0.1"
  end

  test "refuses an archive that does not match its published SHA-256, every time", ctx do
    ReleaseServer.update_files(ctx.server, fn files ->
      Map.new(files, fn {name, body} ->
        if String.ends_with?(name, ".sha256"),
          do: {name, String.duplicate("0", 64) <> "  " <> name},
          else: {name, body}
      end)
    end)

    for _attempt <- 1..2 do
      assert {:error, message} = fetch(ctx, "0.17.0")
      assert message =~ "does not match its published SHA-256"
      assert message =~ "run `mix minimum_cli.check` again"
    end
  end

  test "reuses a verified copy without a request, but not a damaged one", ctx do
    assert {:ok, _} = fetch(ctx, "0.17.0")
    assert ReleaseServer.take_requests(ctx.server) != []

    assert {:ok, _} = fetch(ctx, "0.17.0")
    assert ReleaseServer.take_requests(ctx.server) == []

    [archive] = Path.wildcard(Path.join(ctx.cache, "*.tar.gz"))
    File.write!(archive, "damaged")
    assert {:ok, _} = fetch(ctx, "0.17.0")
    assert ReleaseServer.take_requests(ctx.server) != []
  end

  test "refuses an archive that holds another version", ctx do
    publish(ctx, "0.18.0", "echo goodflows 0.17.0")
    assert {:error, message} = fetch(ctx, "0.18.0")
    assert message =~ "0.18.0"
    assert message =~ "goodflows 0.17.0"
    assert message =~ "The release was published wrong"
  end

  test "says what to do when a release does not run here", ctx do
    publish(ctx, "0.18.0", "echo no such library >&2; exit 127")
    assert {:error, message} = fetch(ctx, "0.18.0")
    assert message =~ "does not run on this machine: --version exited 127: no such library"
    assert message =~ "Run the check on a machine that release supports"
  end

  test "says what to do when the archive holds no CLI", ctx do
    name = CliRelease.archive_name("0.17.0")
    body = "not an archive"
    sha256 = :sha256 |> :crypto.hash(body) |> Base.encode16(case: :lower)

    ReleaseServer.update_files(ctx.server, fn _files ->
      %{name => body, (name <> ".sha256") => sha256}
    end)

    assert {:error, message} = fetch(ctx, "0.17.0")
    assert message =~ "holds no goodflows program"
    assert message =~ "The release was published wrong"
  end

  defp publish(ctx, version, script),
    do: ReleaseServer.publish(ctx.server, ctx.tmp_dir, version, "#!/bin/sh\n#{script}\n")

  defp fetch(ctx, version) do
    dir = Path.join(ctx.tmp_dir, "cli-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    CliRelease.fetch(version, dir, cache: ctx.cache, from: ctx.from, retry: false)
  end
end
