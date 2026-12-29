defmodule GoodFlows.CI.CheckServer do
  @moduledoc """
  Serves this checkout on a free loopback port, with a database, an account, a
  key and a `minimum-cli` project made for one check and dropped after it.

  It runs the test build, which every `ci` job shares, with the settings of a
  real server: the limits and background jobs of `config/runtime.exs`, not
  the small limits and stand-ins of `config/test.exs`.
  """

  require Logger

  alias Ecto.Adapters.Postgres
  alias GoodFlows.{Accounts, Projects, Release, Repo, ReviewPolicies}
  alias GoodFlows.Accounts.User
  alias GoodFlows.CI.{CliWalkthrough, Workspace}
  alias GoodFlowsWeb.Endpoint

  @app :good_flows
  @project "minimum-cli"

  # Read by config/runtime.exs. An empty value also keeps one in an .env file
  # out, so the server never reaches the caller's object store.
  @object_store ~w(CACHE_S3_BUCKET CACHE_S3_ENDPOINT CACHE_S3_ACCESS_KEY_ID CACHE_S3_SECRET_ACCESS_KEY)

  # These keep their test values: they hold what the test build has and a
  # production one would read from secrets.
  @kept [Endpoint, Repo, GoodFlows.Vault, GoodFlows.Mailer]

  @doc """
  Calls `fun` with the running server. The application must be configured
  (`mix app.config`) and not started.
  """
  @spec run((CliWalkthrough.server() -> result)) :: result when result: var
  def run(fun) do
    configure()
    {:ok, _} = Application.ensure_all_started([:postgrex, :ecto_sql, :req])
    drop_abandoned()
    :ok = Postgres.storage_up(Repo.config())

    try do
      :ok = Release.migrate()
      {:ok, _} = Application.ensure_all_started(@app)
      fun.(server())
    after
      Application.stop(@app)
      drop(Repo.config())
    end
  end

  defp configure do
    System.put_env(Map.new(@object_store, &{&1, ""}))
    config = Config.Reader.read!("config/config.exs", env: :prod)
    runtime = Config.Reader.read!("config/runtime.exs", env: :dev)

    settings =
      config |> Config.Reader.merge(runtime) |> Keyword.fetch!(@app) |> Keyword.drop(@kept)

    for {key, _value} <- Application.get_all_env(@app),
        key not in @kept and not Keyword.has_key?(settings, key),
        do: Application.delete_env(@app, key)

    Application.put_all_env([{@app, settings}])
    Application.put_env(:sentry, :dsn, nil)
    # Mix configures the logger only when it starts the application itself.
    Logger.configure(level: :warning)

    merge_env(Repo,
      database: database_prefix() <> System.pid(),
      pool: DBConnection.ConnectionPool,
      pool_size: 10
    )

    merge_env(Endpoint, server: true, http: [ip: {127, 0, 0, 1}, port: 0])
  end

  defp merge_env(key, values),
    do:
      Application.put_env(@app, key, @app |> Application.fetch_env!(key) |> Keyword.merge(values))

  defp server do
    {:ok, {{127, 0, 0, 1}, port}} = Endpoint.server_info(:http)
    url = "http://127.0.0.1:#{port}"
    key = create_project()
    %{url: url, key: key, get: &get("#{url}/api/v1/projects/#{@project}/#{&1}", key)}
  end

  # The project's policy sends page.txt to a person, so its change request has
  # a review item to read.
  defp create_project do
    {:ok, user} = Accounts.register_user(%{email: "check@example.com"}, "check")
    user = user |> User.confirm_changeset() |> Repo.update!()
    {:ok, account} = Accounts.create_account(%{name: "Minimum CLI check"})
    {:ok, account_user} = Accounts.create_account_user(account, user, %{role: :owner})

    {:ok, {api_key, token}} =
      Accounts.create_api_key(account_user, %{"name" => "minimum-cli", "type" => "private"})

    {:ok, project} = Projects.create_project(account, %{"slug" => @project})

    policy = %{
      "format" => "review-policy/1",
      "paths" => [%{"glob" => "page.txt", "outcome" => "needs_review"}]
    }

    {:ok, :created, _version} =
      ReviewPolicies.write(project, account_user, api_key, %{
        "policy" => policy,
        "previous_version" => 0
      })

    token
  end

  defp get(url, key) do
    case Req.get(url, auth: {:bearer, key}, retry: false) do
      {:ok, %{status: 200, body: %{"data" => data}}} -> {:ok, data}
      {:ok, %{status: status, body: body}} -> {:error, "answered #{status} #{inspect(body)}"}
      {:error, error} -> {:error, "failed: #{Exception.message(error)}"}
    end
  end

  # Databases of earlier checks of this checkout that were killed.
  defp drop_abandoned do
    config = Repo.config()
    {:ok, connection} = config |> Keyword.merge(database: "postgres", pool_size: 1) |> connect()

    %{rows: rows} =
      Postgrex.query!(
        connection,
        "SELECT datname FROM pg_database WHERE starts_with(datname, $1)",
        [
          database_prefix()
        ]
      )

    GenServer.stop(connection)

    for [name] <- rows, Workspace.abandoned?(name), do: drop(Keyword.put(config, :database, name))
  end

  defp connect(config),
    do:
      config
      |> Keyword.take(~w(hostname port username password database pool_size)a)
      |> Postgrex.start_link()

  defp drop(config), do: Postgres.storage_down(Keyword.put(config, :force_drop, true))

  # The same for every check of this checkout and no other.
  defp database_prefix do
    {:ok, host} = :inet.gethostname()
    "good_flows_minimum_cli_#{:erlang.phash2({host, File.cwd!()})}_"
  end
end
