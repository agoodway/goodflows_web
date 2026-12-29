defmodule GoodFlows.CI.VersionCheckTest do
  use ExUnit.Case, async: true

  alias GoodFlows.CI.VersionCheck

  @moduletag :tmp_dir

  # Each repository here holds its API as a file, `api.json`, which stands in
  # for building the commit.
  setup %{tmp_dir: tmp} do
    repo = Path.join(tmp, "repo")
    git(tmp, ["init", "--quiet", "--bare", "--initial-branch=main", "origin.git"])
    git(tmp, ["clone", "--quiet", "origin.git", "repo"])
    git(repo, ~w(checkout --quiet -B main))
    commit(repo, "1.1.0", ["id"])
    git(repo, ~w(push --quiet origin main))
    git(repo, ~w(remote set-head origin --auto))
    git(repo, ~w(checkout --quiet -b feature))
    %{repo: repo}
  end

  test "passes when nothing changed", %{repo: repo} do
    assert {:ok, _} = check(repo)
    File.write!(Path.join(repo, "notes.txt"), "not the API")
    git(repo, ~w(add -A))
    git(repo, ~w(commit --quiet -m notes))
    assert {:ok, message} = check(repo)
    assert message =~ "The API is the same"
  end

  test "fails when a field was added and the version stayed", %{repo: repo} do
    commit(repo, "1.1.0", ["id", "name"])

    assert {:error, message} = check(repo)
    assert message =~ "The API changed"
    assert message =~ "the server version stayed at 1.1.0"
    assert message =~ "name added"
  end

  test "one raise covers every API change of a branch", %{repo: repo} do
    commit(repo, "1.2.0", ["id", "name"])
    commit(repo, "1.2.0", ["id", "name", "email"])

    assert {:ok, message} = check(repo)
    assert message =~ "rose from 1.1.0 to 1.2.0"
  end

  test "a lower version is not a raise, and 1.10.0 is above 1.9.0", %{repo: repo} do
    commit(repo, "1.0.9", ["id", "name"])
    assert {:error, message} = check(repo)
    assert message =~ "went from 1.1.0 to 1.0.9"

    commit(repo, "1.10.0", ["id", "name"])
    assert {:ok, _} = check(repo)
  end

  test "fails when only the minimum CLI version changed", %{repo: repo} do
    for minimum <- ["0.18.0", "0.16.0"] do
      commit(repo, "1.1.0", ["id"], minimum)
      assert {:error, message} = check(repo)
      assert message =~ "minimum CLI version changed from 0.17.0 to #{minimum}"
    end
  end

  test "a branch behind the default branch does not answer for its changes", %{repo: repo} do
    git(repo, ~w(checkout --quiet main))
    commit(repo, "1.2.0", ["id", "name"])
    git(repo, ~w(push --quiet origin main))
    git(repo, ~w(checkout --quiet feature))
    git(repo, ~w(commit --quiet --allow-empty -m unrelated))

    assert {:ok, message} = check(repo)
    assert message =~ "The API is the same"
  end

  test "reads uncommitted changes", %{repo: repo} do
    write_api(repo, "1.1.0", ["id", "name"], "0.17.0")
    assert {:error, message} = check(repo)
    assert message =~ "stayed at 1.1.0"

    git(repo, ~w(checkout --quiet main))
    assert {:error, _} = check(repo)
  end

  describe "on the default branch" do
    test "a fast-forwarded commit has nothing to compare", %{repo: repo} do
      commit(repo, "1.2.0", ["id", "name"])
      commit(repo, "1.2.0", ["id", "name", "email"])
      land(repo, ~w(merge --quiet --ff-only feature))

      assert {:ok, message} = check(repo)
      assert message =~ "nothing to compare"
    end

    test "a merge commit is compared with its first parent", %{repo: repo} do
      git(repo, ~w(checkout --quiet -b other))
      commit(repo, "1.2.0", ["id", "name"])
      land(repo, ~w(merge --quiet --no-ff -m first other))
      assert {:ok, message} = check(repo)
      assert message =~ "rose from 1.1.0 to 1.2.0"

      # Another branch from the same start took 1.2.0 as well.
      git(repo, ~w(checkout --quiet feature))
      commit(repo, "1.2.0", ["id", "email"])
      git(repo, ~w(checkout --quiet main))
      git(repo, ~w(merge --quiet --no-ff --no-commit -X ours feature))
      write_api(repo, "1.2.0", ["id", "name", "email"], "0.17.0")
      git(repo, ~w(add -A))
      git(repo, ~w(commit --quiet -m second))
      git(repo, ~w(push --quiet origin main))

      assert {:error, message} = check(repo)
      assert message =~ "stayed at 1.2.0"
      assert message =~ "email added"
    end
  end

  describe "when the comparison commit cannot be read" do
    test "fails without origin's default branch", %{repo: repo} do
      git(repo, ~w(remote set-head origin --delete))
      assert {:error, message} = check(repo)
      assert message =~ "git remote set-head origin --auto"
    end

    test "fails without a common ancestor", %{repo: repo} do
      git(repo, ~w(checkout --quiet --orphan unrelated))
      commit(repo, "1.1.0", ["name"])
      assert {:error, message} = check(repo)
      assert message =~ "no merge base"
    end

    test "fails on a merge commit whose parent a shallow clone lacks", ctx do
      commit(ctx.repo, "1.2.0", ["id", "name"])
      land(ctx.repo, ~w(merge --quiet --no-ff -m merge feature))
      url = "file://" <> Path.join(ctx.tmp_dir, "origin.git")
      git(ctx.tmp_dir, ["clone", "--quiet", "--depth=1", url, "shallow"])

      assert {:error, message} = check(Path.join(ctx.tmp_dir, "shallow"))
      assert message =~ "Cannot read commit"
      assert message =~ "--unshallow"
    end

    test "fails when the commit does not build", %{repo: repo} do
      commit(repo, "1.2.0", ["id", "name"])

      assert {:error, "does not build"} =
               VersionCheck.run(repo, fn {:commit, _} -> {:error, "does not build"} end)
    end
  end

  defp land(repo, merge) do
    git(repo, ~w(checkout --quiet main))
    git(repo, merge)
    git(repo, ~w(push --quiet origin main))
  end

  defp check(repo) do
    VersionCheck.run(repo, fn
      :working_tree -> repo |> Path.join("api.json") |> File.read!() |> decode()
      {:commit, sha} -> repo |> git(["show", sha <> ":api.json"]) |> decode()
    end)
  end

  defp decode(json) do
    %{"document" => document, "minimum" => minimum} = Jason.decode!(json)
    {:ok, %{document: document, minimum_cli_version: minimum}}
  end

  defp commit(repo, version, fields, minimum \\ "0.17.0") do
    write_api(repo, version, fields, minimum)
    git(repo, ~w(add -A))
    git(repo, ["commit", "--quiet", "--allow-empty", "-m", "#{version} #{inspect(fields)}"])
  end

  defp write_api(repo, version, fields, minimum) do
    schema = %{"properties" => Map.new(fields, &{&1, %{"type" => "string"}})}
    response = %{"content" => %{"application/json" => %{"schema" => schema}}}

    document = %{
      "info" => %{"version" => version},
      "paths" => %{"/api/v1/me" => %{"get" => %{"responses" => %{"200" => response}}}}
    }

    json = Jason.encode!(%{document: document, minimum: minimum}, pretty: true)
    File.write!(Path.join(repo, "api.json"), json)
  end

  defp git(dir, args) do
    identity = ~w(-c user.name=test -c user.email=test@example.com -c commit.gpgsign=false)
    {output, status} = System.cmd("git", identity ++ args, cd: dir, stderr_to_stdout: true)
    assert status == 0, "git #{Enum.join(args, " ")}: #{output}"
    output
  end
end
