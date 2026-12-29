defmodule GoodFlows.CI.CliWalkthroughTest do
  # The caller's GOODFLOWS_* settings belong to the whole VM.
  use ExUnit.Case, async: false

  alias GoodFlows.CI.CliWalkthrough

  @moduletag :tmp_dir

  @url "http://127.0.0.1:1"
  @key "sk_made_for_the_check"

  # A CLI that does what the walkthrough needs from each command and notes what
  # the server would then hold. It records the names in its environment, and
  # the values of only three, so a leak does not store the caller's secrets.
  # `fail` and `skip` name commands that fail, or that pass and do nothing.
  @stub ~S"""
  #!/usr/bin/env bash
  state=$(dirname "$0")
  env | sed 's/=.*//' >>"$state/env"
  printf '%s\n' "$GOODFLOWS_URL" "$GOODFLOWS_API_KEY" "$HOME" >"$state/settings"
  op="$1"; [[ $1 == run ]] || op="$1-$2"
  if [[ $op == "$(cat "$state/fail" 2>/dev/null)" ]]; then echo "server says no" >&2; exit 2; fi
  if [[ $op == "$(cat "$state/skip" 2>/dev/null)" ]]; then exit 0; fi
  case $op in
    cr-push) git push -q -u origin HEAD 2>/dev/null ;;
    cr-verdict) echo '{"type":"change_request_verdict","verdict":{"state":"pending","head":"'$(git rev-parse HEAD)'","reasons":[{"rule":"path"}]}}' ;;
    cr-review) echo '{"type":"review_packet","packet":{"items":[{"id":"item-1"}]}}' ;;
    change-new) mkdir -p "goodflows/changes/$3" && echo draft >"goodflows/changes/$3/change.md" ;;
    change-push) cp -R "goodflows/changes/$3" "$state/pushed" ;;
    change-pull) mkdir -p goodflows/changes && cp -R "$state/pushed" "goodflows/changes/$3" ;;
  esac
  git rev-parse HEAD >"$state/did-$op"
  """

  @steps %{
    "run" => "uploading a run",
    "cr-open" => "opening a change request",
    "cr-push" => "pushing a change request",
    "cr-scenarios" => "uploading a scenario set",
    "cr-verdict" => "reading a verdict",
    "cr-review" => "reading a review",
    "change-new" => "creating a change",
    "change-push" => "pushing a change",
    "change-pull" => "pulling a change",
    "change-move" => "approving a change"
  }

  setup %{tmp_dir: tmp} do
    state = Path.join(tmp, "state")
    dir = Path.join(tmp, "work")
    Enum.each([state, dir], &File.mkdir_p!/1)
    cli = Path.join(state, "goodflows")
    File.write!(cli, @stub)
    File.chmod!(cli, 0o755)
    %{cli: cli, state: state, dir: dir}
  end

  defp walk(ctx) do
    server = %{url: @url, key: @key, get: &held(ctx.state, &1)}
    CliWalkthrough.run(ctx.cli, server, ctx.dir, &send(self(), {:step, &1}))
  end

  # What a server that did as the CLI told it would answer.
  defp held(state, "workflow-runs") do
    sha = did(state, "run")
    {:ok, if(sha, do: [%{"outcome" => "passed", "source" => %{"commit" => sha}}], else: [])}
  end

  defp held(state, "change-requests/1"),
    do: found(did(state, "cr-open"), %{"head" => did(state, "cr-push")})

  defp held(state, "change-requests/1/verdict") do
    {:ok,
     %{"state" => "pending", "head" => did(state, "cr-push"), "reasons" => [%{"rule" => "path"}]}}
  end

  defp held(_state, "change-requests/1/review"), do: {:ok, %{"items" => [%{"id" => "item-1"}]}}

  defp held(state, "change-requests/1/scenario-sets"),
    do: {:ok, %{"diff" => %{"current" => did(state, "cr-scenarios")}}}

  defp held(state, "changes/add-login") do
    pushed = Path.join(state, "pushed")

    files =
      for path <- Path.wildcard(pushed <> "/**"),
          File.regular?(path),
          do: %{"path" => Path.relative_to(path, pushed), "text" => File.read!(path)}

    change = %{"files" => files, "approved" => did(state, "change-move") != nil}
    found(did(state, "change-new"), change)
  end

  defp found(nil, _data), do: {:error, "answered 404"}
  defp found(_created, data), do: {:ok, data}

  # The commit the CLI was at when it ran `op`, or nil when it did not.
  defp did(state, op) do
    case File.read(Path.join(state, "did-" <> op)) do
      {:ok, head} -> String.trim(head)
      {:error, :enoent} -> nil
    end
  end

  test "passes when every command works and the server holds each result", ctx do
    assert walk(ctx) == :ok
    did = for "did-" <> op <- File.ls!(ctx.state), do: op
    assert Enum.sort(did) == Enum.sort(Map.keys(@steps))
    for {_op, step} <- @steps, do: assert_received({:step, ^step})
  end

  for {op, step} <- @steps do
    test "fails and names the step when #{step} fails", ctx do
      File.write!(Path.join(ctx.state, "fail"), unquote(op))
      assert {:error, message} = walk(ctx)
      assert message =~ unquote(step)
      assert message =~ "exited 2: server says no"
    end

    test "fails when #{step} passes without its result", ctx do
      File.write!(Path.join(ctx.state, "skip"), unquote(op))
      assert {:error, message} = walk(ctx)
      assert message =~ unquote(step)
    end
  end

  test "never gives the CLI the caller's URL, key or home", ctx do
    decoy = Path.join(ctx.tmp_dir, "decoy")

    caller = %{
      "GOODFLOWS_URL" => "http://decoy.invalid",
      "GOODFLOWS_API_KEY" => "sk_decoy",
      "GOODFLOWS_OTHER" => "decoy",
      "HOME" => decoy
    }

    original = Map.new(caller, fn {name, _} -> {name, System.get_env(name)} end)
    on_exit(fn -> System.put_env(original) end)
    System.put_env(caller)

    assert walk(ctx) == :ok

    [url, key, home] =
      ctx.state |> Path.join("settings") |> File.read!() |> String.split("\n", trim: true)

    assert {url, key} == {@url, @key}
    assert String.starts_with?(home, ctx.dir)

    names = ctx.state |> Path.join("env") |> File.read!() |> String.split("\n") |> Enum.uniq()
    refute "GOODFLOWS_OTHER" in names
    refute "MIX_ENV" in names
  end
end
