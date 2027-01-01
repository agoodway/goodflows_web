defmodule GoodFlowsWeb.HowToLive do
  @moduledoc """
  Account-scoped setup guide: connect MCP clients to this account's server,
  set up coding agents with the goodflows CLI, and call the JSON API.
  """
  use GoodFlowsWeb, :live_view

  alias GoodFlows.MCP.Authorization
  alias GoodFlows.Oauth

  @impl true
  def mount(_params, _session, socket) do
    account = socket.assigns.current_account
    mcp_url = Oauth.account_mcp_url(account.slug)
    origin = GoodFlowsWeb.Endpoint.url()

    {:ok,
     assign(socket,
       page_title: "How to",
       active_nav: :how_to,
       breadcrumbs: [
         %{label: "Dashboard", to: ~p"/dashboard/accounts/#{account.slug}"},
         %{label: "How to"}
       ],
       mcp_url: mcp_url,
       clients: clients(mcp_url),
       tools: tools_by_scope(),
       env: "export GOODFLOWS_URL=#{origin}\nexport GOODFLOWS_API_KEY=sk_…",
       me_url: url(~p"/api/v1/me")
     )}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div id="how-to" class="space-y-4 lg:space-y-6">
      <.header icon="hero-book-open">
        How to
        <:subtitle>
          Connect agents, the goodflows CLI and scripts to {@current_account.name}.
        </:subtitle>
      </.header>

      <.panel id="how-to-mcp" title="Connect an MCP client" icon="hero-cpu-chip">
        <div class="space-y-4 text-sm">
          <p class="text-muted">
            This account has its own MCP server over Streamable HTTP. Clients sign in with
            OAuth as you, so there is no API key to paste. Each account has a separate URL.
          </p>
          <p id="how-to-setup-guide-note" class="text-muted">
            Clients marked setup guide follow that client's usual setup and have not been
            tested against GoodFlows yet.
          </p>
          <.command id="how-to-mcp-url" value={@mcp_url} label="Copy MCP URL" prompt={false} />
          <.list>
            <:item :for={{scope, label, tools} <- @tools} title={label}>
              <span id={"how-to-scope-#{scope}"} class="inline-flex flex-wrap justify-end gap-1">
                <.tag :for={tool <- tools}>{tool}</.tag>
              </span>
            </:item>
          </.list>
          <p id="how-to-decide-note" class="text-muted">
            <code>move_change</code>, <code>answer_question</code>
            and <code>approve_merge</code>
            decide in your name, so they need <code>mcp:decide</code>. Most clients do not ask for
            it: tick its box on the page where you allow the client. To give it to a client that is
            already connected, sign that client in again. Signing in again with the box unticked
            leaves it out of the new sign-in only: access the client already has keeps it.
          </p>
          <p id="how-to-policy-note" class="text-muted">
            <code>set_review_policy</code>
            changes the rules that decide whether change requests can merge, so it needs <code>mcp:policy</code>. That scope has its own box on the same page and works the same
            way. The tool works only for an owner or admin of this account.
          </p>
          <p id="how-to-webhooks-note" class="text-muted">
            <code>register_webhook</code>, <code>list_webhooks</code>
            and <code>delete_webhook</code>
            need <code>mcp:webhooks</code>, which only a service account connection holds: when
            an owner or admin connects the service account, they tick Manage its own webhooks for
            each project where it is the orchestrator. A webhook goes to a Grok routine URL or to
            a URL an owner or admin approved on the service accounts page. It starts sending events
            only after someone enters the receiver's key on the <code>setup_url</code>
            the registration returns, which works once and for 15 minutes, and the receiver
            answers 200 to a verification ping.
          </p>
        </div>
      </.panel>

      <div id="how-to-clients" class="grid items-start gap-4 lg:grid-cols-2 lg:gap-6">
        <.panel :for={client <- @clients} id={client.id} title={client.title}>
          <:actions>
            <span :if={client[:guide]} id={"#{client.id}-guide"} class="mr-2">
              <.status_badge>Setup guide</.status_badge>
            </span>
            <.copy_button
              id={"#{client.id}-copy"}
              value={client.copy}
              label={"Copy #{client.title} setup"}
            />
          </:actions>
          <div class="space-y-3 text-sm">
            <.code_block :if={client.kind == :line} class="code-block-wrap">
              <:line>{client.copy}</:line>
            </.code_block>
            <.code_block :if={client.kind == :source} title={client.file}>
              <:source>{client.copy}</:source>
            </.code_block>
            <p class="text-muted">{client.note}</p>
          </div>
        </.panel>
      </div>

      <.panel id="how-to-agents" title="Set up a coding agent" icon="hero-command-line">
        <ol class="space-y-5 text-sm">
          <.step number="1" title="Create a private key">
            The CLI reports runs, change requests and verify runs with an <code>sk_</code>
            key.
            <.text_link navigate={~p"/dashboard/accounts/#{@current_account.slug}/api-keys"}>
              Go to API keys
            </.text_link>
          </.step>
          <.step number="2" title="Point the CLI at GoodFlows">
            Set these in the agent's environment, then name a project slug under
            <code>[reporting]</code>
            in <code>goodflows.toml</code>.
            <:body>
              <.command id="how-to-env" value={@env} label="Copy environment" />
            </:body>
          </.step>
          <.step number="3" title="Install the agent skills">
            Writes the change request and CI skills where the agent loads them and points
            <code>AGENTS.md</code>
            at <code>goodflows schema</code>. Pass <code>--harness</code>
            (<code>amp</code>, <code>claude</code>, <code>codex</code>, <code>cursor</code>, <code>grok</code>…) when it is not detected.
            <:body>
              <.command id="how-to-skills" value="goodflows skills install" label="Copy command" />
            </:body>
          </.step>
          <.step number="4" title="Let the agent run CI">
            <code>goodflows mcp</code>
            serves run, wait, status and last as a local stdio MCP server. Run
            <code>goodflows agents</code>
            for exit codes and how to read a failure.
            <:body>
              <.command
                id="how-to-local-mcp"
                value="claude mcp add goodflows-ci -- goodflows mcp"
                label="Copy command"
              />
            </:body>
          </.step>
        </ol>
      </.panel>

      <.panel id="how-to-api" title="Call the API" icon="hero-code-bracket-square">
        <:actions>
          <.button href={~p"/api/v1/docs"} variant="ghost" size="sm" icon="hero-book-open">
            API reference
          </.button>
        </:actions>
        <div class="space-y-4 text-sm">
          <p class="text-muted">
            Use the JSON API for scripts and services. Send the key as <code>Authorization: Bearer</code>; keys act as you within this account.
          </p>
          <.list>
            <:item title="Public key">
              <.tag>pk_</.tag>
              Reads
            </:item>
            <:item title="Private key">
              <.tag>sk_</.tag>
              Reads and writes
            </:item>
            <:item title="Cache key">
              <.tag>ck_</.tag>
              One project's cache, minted by the API
            </:item>
          </.list>
          <.command
            id="how-to-api-me"
            value={~s(curl -H "Authorization: Bearer $GOODFLOWS_API_KEY" #{@me_url})}
            label="Copy command"
          />
          <div class="flex flex-wrap items-center gap-2">
            <.button
              id="how-to-api-keys"
              navigate={~p"/dashboard/accounts/#{@current_account.slug}/api-keys"}
              variant="primary"
              size="sm"
              icon="hero-key"
            >
              Manage API keys
            </.button>
            <.button id="how-to-api-spec" href={~p"/api/v1/openapi"} variant="ghost" size="sm">
              OpenAPI document
            </.button>
          </div>
        </div>
      </.panel>
    </div>
    """
  end

  attr :number, :string, required: true
  attr :title, :string, required: true
  slot :inner_block, required: true
  slot :body

  defp step(assigns) do
    ~H"""
    <li class="flex items-start gap-3">
      <.tag>{@number}</.tag>
      <div class="min-w-0 flex-1">
        <p class="font-medium">{@title}</p>
        <p class="mt-1 text-muted">{render_slot(@inner_block)}</p>
        {render_slot(@body)}
      </div>
    </li>
    """
  end

  attr :id, :string, required: true
  attr :value, :string, required: true
  attr :label, :string, required: true
  attr :prompt, :boolean, default: true

  defp command(assigns) do
    ~H"""
    <div id={@id} class="mt-2 flex items-start gap-2">
      <.code_block :if={@prompt} class="code-block-wrap min-w-0 flex-1">
        <:line :for={line <- String.split(@value, "\n")}>{line}</:line>
      </.code_block>
      <.code_block :if={!@prompt} class="code-block-wrap min-w-0 flex-1">
        <:source>{@value}</:source>
      </.code_block>
      <.copy_button id={"#{@id}-copy"} value={@value} label={@label} class="mt-1.5" />
    </div>
    """
  end

  defp tools_by_scope do
    scopes = Authorization.tool_scopes()

    for {scope, label} <- [
          {"mcp:read", "Read (mcp:read)"},
          {"mcp:write", "Write (mcp:write)"},
          {"mcp:decide", "Decide (mcp:decide)"},
          {"mcp:policy", "Review policy (mcp:policy)"},
          {"mcp:webhooks", "Webhooks (mcp:webhooks)"}
        ] do
      tools = for {tool, ^scope} <- scopes, do: tool
      {String.replace(scope, ":", "-"), label, Enum.sort(tools)}
    end
  end

  defp clients(mcp_url) do
    [
      %{
        id: "how-to-client-amp",
        title: "Amp",
        kind: :line,
        copy: "amp mcp remote --personal add goodflows #{mcp_url} --auth oauth",
        note: "Amp signs in through ampcode.com, so the server works in every Amp client and orb."
      },
      %{
        id: "how-to-client-claude-code",
        title: "Claude Code",
        kind: :line,
        copy: "claude mcp add --transport http goodflows #{mcp_url}",
        note: "Then run /mcp in a session to sign in."
      },
      %{
        id: "how-to-client-codex",
        title: "Codex",
        kind: :line,
        copy: "codex mcp add goodflows --url #{mcp_url}",
        note: "Then run codex mcp login goodflows.",
        guide: true
      },
      %{
        id: "how-to-client-grok-cli",
        title: "Grok CLI",
        kind: :line,
        copy: "grok mcp add --transport http goodflows #{mcp_url}",
        note: "Then sign in from /mcps.",
        guide: true
      },
      %{
        id: "how-to-client-cursor",
        title: "Cursor",
        kind: :source,
        file: ".cursor/mcp.json",
        copy: ~s({\n  "mcpServers": {\n    "goodflows": { "url": "#{mcp_url}" }\n  }\n}),
        note: "Cursor asks you to sign in when it first connects.",
        guide: true
      },
      %{
        id: "how-to-client-chatgpt",
        title: "ChatGPT",
        kind: :line,
        copy: mcp_url,
        note:
          "Turn on Developer mode, then in Apps & Connectors choose Create. " <>
            "Paste this URL, pick OAuth and leave the client ID empty."
      }
    ]
  end
end
