defmodule GoodFlows.ReleaseServer do
  @moduledoc """
  A loopback stand-in for the place that has the goodflows releases. It
  answers with the files it was given, 404 for any other, and keeps the path
  of each request.
  """
  @behaviour Plug

  import Plug.Conn

  alias GoodFlows.CI.CliRelease

  @type t :: %{url: String.t(), agent: pid()}

  @doc "Starts a server on a free port under the test supervisor. `url` has its releases."
  @spec start!() :: t()
  def start! do
    ref = make_ref()

    agent =
      ExUnit.Callbacks.start_supervised!(
        Supervisor.child_spec({Agent, fn -> %{files: %{}, requests: []} end}, id: {:agent, ref})
      )

    server =
      ExUnit.Callbacks.start_supervised!(
        Supervisor.child_spec(
          {Bandit, plug: {__MODULE__, agent}, ip: :loopback, port: 0, startup_log: false},
          id: {:bandit, ref}
        )
      )

    {:ok, {_ip, port}} = ThousandIsland.listener_info(server)
    %{url: "http://127.0.0.1:#{port}", agent: agent}
  end

  @doc "The paths requested since the last call, oldest first."
  @spec take_requests(t()) :: [String.t()]
  def take_requests(server),
    do: Agent.get_and_update(server.agent, &{Enum.reverse(&1.requests), %{&1 | requests: []}})

  @doc "Changes the files the server has, a map of name to contents."
  @spec update_files(t(), (map() -> map())) :: :ok
  def update_files(server, fun), do: Agent.update(server.agent, &%{&1 | files: fun.(&1.files)})

  @doc "Publishes release `version` with the script `cli` as its program. `dir` is for its files."
  @spec publish(t(), Path.t(), String.t(), String.t()) :: :ok
  def publish(server, dir, version, cli) do
    name = CliRelease.archive_name(version)
    path = Path.join(dir, name)
    bin = Path.join(dir, "goodflows")
    File.write!(bin, cli)
    File.chmod!(bin, 0o755)
    {_, 0} = System.cmd("tar", ["-czf", path, "-C", dir, "goodflows"])
    archive = File.read!(path)
    sha256 = :sha256 |> :crypto.hash(archive) |> Base.encode16(case: :lower)
    files = %{name => archive, (name <> ".sha256") => "#{sha256}  #{name}\n"}
    update_files(server, &Map.merge(&1, files))
  end

  @impl Plug
  def init(agent), do: agent

  @impl Plug
  def call(conn, agent) do
    file =
      Agent.get_and_update(agent, fn state ->
        {state.files[Path.basename(conn.request_path)],
         %{state | requests: [conn.request_path | state.requests]}}
      end)

    if file, do: send_resp(conn, 200, file), else: send_resp(conn, 404, "Not Found")
  end
end
