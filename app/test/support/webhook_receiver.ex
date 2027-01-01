defmodule GoodFlows.WebhookReceiver do
  @moduledoc """
  A loopback HTTP server for webhook tests. Every request is sent to the
  test process as `{:webhook_request, ref, request}`, where `request` has
  `method`, `path`, `query`, `headers` (a map of lowercase names) and
  `body`. Responses come from a script (`script/2`), one per request:
  `{status, headers}`, `{:delay, ms, status}` to answer `status` after
  `ms` milliseconds, or `:hang` to answer only after 15 seconds. An empty
  script answers `200`.
  """
  @behaviour Plug

  import Plug.Conn

  @doc """
  Starts a receiver under the test supervisor. Returns `ref`, `port`,
  `url` (`http://127.0.0.1:<port>/hook?token=secret-<n>`) and `agent`.
  """
  def start! do
    ref = make_ref()
    test = self()

    agent =
      ExUnit.Callbacks.start_supervised!(
        Supervisor.child_spec({Agent, fn -> [] end}, id: {:agent, ref})
      )

    server =
      ExUnit.Callbacks.start_supervised!(
        Supervisor.child_spec(
          {Bandit,
           plug: {__MODULE__, %{agent: agent, test: test, ref: ref}},
           ip: :loopback,
           port: 0,
           startup_log: false},
          id: {:bandit, ref}
        )
      )

    {:ok, {_ip, port}} = ThousandIsland.listener_info(server)
    secret = "secret-#{System.unique_integer([:positive])}"

    %{
      ref: ref,
      port: port,
      agent: agent,
      url: "http://127.0.0.1:#{port}/hook/#{secret}?token=#{secret}",
      secret: secret
    }
  end

  @doc "Sets the responses of the next requests, in order."
  def script(%{agent: agent}, responses), do: Agent.update(agent, fn _old -> responses end)

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(conn, %{agent: agent, test: test, ref: ref}) do
    {:ok, body, conn} = read_body(conn)

    send(
      test,
      {:webhook_request, ref,
       %{
         method: conn.method,
         path: conn.request_path,
         query: conn.query_string,
         headers: Map.new(conn.req_headers),
         body: body,
         at: System.monotonic_time(:millisecond),
         received_at: DateTime.utc_now()
       }}
    )

    case Agent.get_and_update(agent, fn
           [] -> {{200, []}, []}
           [next | rest] -> {next, rest}
         end) do
      :hang ->
        Process.sleep(15_000)
        send_resp(conn, 200, "")

      {:delay, ms, status} ->
        Process.sleep(ms)
        send_resp(conn, status, "receiver body")

      {status, headers} ->
        conn |> merge_resp_headers(headers) |> send_resp(status, "receiver body")
    end
  end
end
