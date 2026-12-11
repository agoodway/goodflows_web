defmodule GoodFlows.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  alias GoodFlows.Spry.Config, as: SpryConfig
  alias GoodFlows.Spry.Redaction, as: SpryRedaction

  @impl true
  def start(_type, _args) do
    # Before any handler is attached, so no handler sees an unredacted
    # Sprites token from SDK process state.
    SpryRedaction.install_logger_filter()
    Logger.add_handlers(:good_flows)
    SpryConfig.validate!()

    children =
      [
        GoodFlowsWeb.Telemetry,
        GoodFlows.Repo,
        GoodFlows.Vault,
        GoodFlows.Spry.Executions,
        {Task.Supervisor, name: GoodFlows.Spry.TaskSupervisor},
        {Task.Supervisor, name: GoodFlows.StoredChanges.ValidationSupervisor},
        GoodFlows.StoredChanges.ValidationSlots,
        {Phoenix.PubSub, name: GoodFlows.PubSub},
        {Registry, keys: :duplicate, name: GoodFlows.ProjectEvents.waiters()},
        GoodFlows.ProjectEvents.Listener,
        GoodFlows.Oauth.MetadataCache,
        {Arbor.MCP.Server.Runtime,
         name: GoodFlows.MCP.Runtime,
         transport: :mounted_http,
         handler: GoodFlowsWeb.MCP.Server,
         handler_args: [],
         request_timeout_ms: 30_000,
         services: [replay_cache: []]}
      ] ++
        webhook_children() ++
        pgflow_children() ++
        [
          {DNSCluster, query: Application.get_env(:good_flows, :dns_cluster_query) || :ignore},
          GoodFlowsWeb.TestReportAdmission,
          GoodFlowsWeb.PublicDownloadLimiter,
          GoodFlowsWeb.Endpoint
        ]

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: GoodFlows.Supervisor]
    Supervisor.start_link(children, opts)
  end

  defp webhook_children do
    if Application.get_env(:good_flows, :webhook_dispatcher, true),
      do: [GoodFlows.Webhooks.Dispatcher],
      else: []
  end

  defp pgflow_children do
    case Application.get_env(:good_flows, PgFlow) do
      opts when is_list(opts) -> pgflow_children(opts)
      _other -> []
    end
  end

  # ShutdownDrain starts before PgFlow so it terminates after PgFlow's
  # workers and finalizes any run they left running.
  @doc false
  def pgflow_children(opts) do
    [
      GoodFlows.Spry.ShutdownDrain,
      {PgFlow, opts},
      GoodFlows.Spry.ReaperScheduler,
      GoodFlows.Caches.SweepScheduler,
      GoodFlows.MergeLeases.ExpiryScheduler
    ]
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    GoodFlowsWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
