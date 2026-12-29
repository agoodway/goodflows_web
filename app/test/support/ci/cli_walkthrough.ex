defmodule GoodFlows.CI.CliWalkthrough do
  @moduledoc """
  Drives a goodflows CLI through the commands the server has to support, in a
  Git repository made for it, and checks after each one that the server holds
  the result.
  """

  alias GoodFlows.CI.Command

  @files Path.expand("walkthrough", __DIR__)
  @change "add-login"
  @change_dir "goodflows/changes/" <> @change

  @steps [
    {"uploading a run", :upload_run},
    {"opening a change request", :open_change_request},
    {"pushing a change request", :push_change_request},
    {"uploading a scenario set", :upload_scenarios},
    {"reading a verdict", :read_verdict},
    {"reading a review", :read_review},
    {"creating a change", :create_change},
    {"pushing a change", :push_change},
    {"pulling a change", :pull_change},
    {"approving a change", :approve_change}
  ]

  @typedoc """
  The server to drive: its URL, a private key, and a function that reads a
  path under its `minimum-cli` project.
  """
  @type server :: %{
          url: String.t(),
          key: String.t(),
          get: (String.t() -> {:ok, term()} | {:error, String.t()})
        }

  @doc """
  Runs every step with the program `cli`. `dir` is an empty directory for its
  files, and `on_step` is called with the name of each step before it runs.
  """
  @spec run(Path.t(), server(), Path.t(), (String.t() -> term())) :: :ok | {:error, String.t()}
  def run(cli, server, dir, on_step) do
    context = %{
      cli: cli,
      server: server,
      home: Path.join(dir, "home"),
      repo: Path.join(dir, "repo")
    }

    File.mkdir_p!(context.home)
    create_repo(context, Path.join(dir, "origin.git"))

    Enum.reduce_while(@steps, :ok, fn {name, step}, :ok ->
      on_step.(name)

      case step(step, context) do
        :ok -> {:cont, :ok}
        {:error, reason} -> {:halt, {:error, "#{name} failed: #{reason}"}}
      end
    end)
  end

  defp step(:upload_run, context) do
    with {:ok, _} <- goodflows(context, ["run"]) do
      head = head(context)

      holds(context, "workflow-runs", fn runs ->
        match?([%{"outcome" => "passed", "source" => %{"commit" => ^head}}], runs)
      end)
    end
  end

  defp step(:open_change_request, context) do
    with {:ok, _} <- goodflows(context, ["cr", "open", "--title", "Add a page"]),
         do: holds(context, "change-requests/1", &is_map/1)
  end

  defp step(:push_change_request, context) do
    with {:ok, _} <- goodflows(context, ["cr", "push", "--", "-u", "origin", "HEAD"]) do
      head = head(context)
      holds(context, "change-requests/1", &(&1["head"] == head))
    end
  end

  defp step(:upload_scenarios, context) do
    set = Path.join(@files, "scenarios.md")

    with {:ok, _} <- goodflows(context, ["cr", "scenarios", "upload", set]),
         do: holds(context, "change-requests/1/scenario-sets", &(&1["diff"]["current"] != nil))
  end

  defp step(:read_verdict, context) do
    with {:ok, event} <- goodflows_json(context, ["cr", "verdict", "--json"]) do
      read = verdict(event["verdict"])
      holds(context, "change-requests/1/verdict", &(verdict(&1) == read and &1["reasons"] != []))
    end
  end

  defp step(:read_review, context) do
    with {:ok, event} <- goodflows_json(context, ["cr", "review", "--json"]) do
      read = item_ids(event["packet"])
      holds(context, "change-requests/1/review", &(item_ids(&1) == read and read != []))
    end
  end

  defp step(:create_change, context) do
    with {:ok, _} <- goodflows(context, ["change", "new", @change, "--title", "Sign in"]),
         do: holds(context, "changes/" <> @change, &is_map/1)
  end

  defp step(:push_change, context) do
    File.cp_r!(Path.join(@files, "change"), Path.join(context.repo, @change_dir))

    with {:ok, _} <- goodflows(context, ["change", "push", @change]),
         do: holds(context, "changes/" <> @change, &(stored_files(&1) == change_files()))
  end

  defp step(:pull_change, context) do
    File.rm_rf!(Path.join(context.repo, @change_dir))

    with {:ok, _} <- goodflows(context, ["change", "pull", @change]) do
      if files_in(Path.join(context.repo, @change_dir)) == change_files(),
        do: :ok,
        else: {:error, "the command passed, but did not write the files that were pushed"}
    end
  end

  defp step(:approve_change, context) do
    with {:ok, _} <- goodflows(context, ["change", "move", @change, "ready_for_agent"]),
         do: holds(context, "changes/" <> @change, &(&1["approved"] == true))
  end

  defp holds(context, path, expected?) do
    case context.server.get.(path) do
      {:ok, data} ->
        if expected?.(data),
          do: :ok,
          else:
            {:error,
             "the command passed, but the server does not hold its result: GET #{path} answered #{inspect(data)}"}

      {:error, reason} ->
        {:error,
         "the command passed, but the server does not hold its result: GET #{path} #{reason}"}
    end
  end

  defp verdict(verdict) when is_map(verdict),
    do: {verdict["state"], verdict["head"], Enum.map(verdict["reasons"] || [], & &1["rule"])}

  defp verdict(_none), do: nil

  defp item_ids(packet), do: Enum.map(packet["items"] || [], & &1["id"])

  defp stored_files(change), do: Map.new(change["files"] || [], &{&1["path"], &1["text"]})

  defp change_files, do: files_in(Path.join(@files, "change"))

  defp files_in(dir) do
    for path <- Path.wildcard(dir <> "/**"), File.regular?(path), into: %{} do
      {Path.relative_to(path, dir), File.read!(path)}
    end
  end

  defp create_repo(context, origin) do
    git(context, Path.dirname(origin), ["init", "--quiet", "--bare", origin])
    git(context, Path.dirname(origin), ["init", "--quiet", context.repo])
    git(context, ~w(checkout --quiet -B main))
    File.cp!(Path.join(@files, "goodflows.toml"), Path.join(context.repo, "goodflows.toml"))
    File.write!(Path.join(context.repo, ".gitignore"), "/.goodflows/\n")
    commit(context, "start")
    git(context, ["remote", "add", "origin", origin])
    git(context, ~w(push --quiet origin main))
    git(context, ~w(checkout --quiet -b feature))
    File.write!(Path.join(context.repo, "page.txt"), "a page\n")
    commit(context, "add a page")
  end

  defp commit(context, message) do
    git(context, ~w(add --all))
    identity = ["-c", "user.name=check", "-c", "user.email=check@example.com"]
    git(context, identity ++ ["commit", "--quiet", "-m", message])
  end

  defp head(context), do: context |> git(~w(rev-parse HEAD)) |> String.trim()

  defp git(context, dir \\ nil, args) do
    options = [cd: dir || context.repo, env: env(context)]

    case Command.run(System.find_executable("git"), args, options) do
      {:ok, output} -> output
      {:error, reason} -> raise "git #{Enum.join(args, " ")} #{reason}"
    end
  end

  defp goodflows_json(context, args) do
    with {:ok, output} <- goodflows(context, args) do
      # Progress lines may come before the event.
      event = output |> String.split("\n", trim: true) |> List.last("") |> Jason.decode()

      case event do
        {:ok, %{} = event} -> {:ok, event}
        _not_json -> {:error, "the command passed, but printed no JSON: #{output}"}
      end
    end
  end

  defp goodflows(context, args) do
    with {:error, reason} <- Command.run(context.cli, args, cd: context.repo, env: env(context)),
         do: {:error, "`goodflows #{Enum.join(args, " ")}` #{reason}"}
  end

  # The whole environment of the CLI and of Git. The CLI reads `~/.env` too, so
  # the caller's home stays out along with its GOODFLOWS_* settings.
  defp env(context) do
    %{
      "PATH" => System.fetch_env!("PATH"),
      "HOME" => context.home,
      "GOODFLOWS_URL" => context.server.url,
      "GOODFLOWS_API_KEY" => context.server.key,
      "GIT_CONFIG_NOSYSTEM" => "1",
      "NO_COLOR" => "1"
    }
  end
end
