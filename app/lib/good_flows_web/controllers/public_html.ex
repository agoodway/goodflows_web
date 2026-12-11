defmodule GoodFlowsWeb.PublicHTML do
  @moduledoc "Stateless HTML pages for project visitors."
  use GoodFlowsWeb, :html

  alias GoodFlowsWeb.PublicReleaseComponents, as: Releases

  @doc "Browser title and visible heading."
  def title(%{type: :account, account: account}), do: account
  def title(%{type: :project, data: p}), do: p.name || p.slug
  def title(%{type: :releases, project: slug}), do: "#{slug} releases"
  def title(%{type: :release, project: slug, data: r}), do: "#{slug} #{r.version}"

  @doc "Shared page frame and discovery links."
  def show(assigns) do
    ~H"""
    <Layouts.app flash={%{}} stateless>
      <.breadcrumbs :if={@page.project} items={breadcrumbs_for(@page)} />
      <div class="space-y-4 wrap-anywhere">
        <.content page={@page} data={@page.data} />
      </div>
      <footer class="flex flex-wrap items-center gap-4 border-t border-[var(--line)] pt-4 font-mono text-xs">
        <span class="text-muted">// Formats</span>
        <.text_link :for={{label, _, url} <- @page.links} href={url}>{label}</.text_link>
      </footer>
    </Layouts.app>
    """
  end

  defp breadcrumbs_for(page) do
    account = %{label: page.account, to: page.account_url}
    project = %{label: page.project, to: page.project_url}
    releases = %{label: "Releases", to: page.project_url <> "/releases"}

    case page.type do
      :project -> [account, %{label: page.project}]
      :releases -> [account, project, %{label: "Releases"}]
      :release -> [account, project, releases, %{label: page.data.version}]
    end
  end

  defp content(%{page: %{type: :account}} = assigns) do
    ~H"""
    <.header icon="hero-building-office-2">{title(@page)}</.header>
    <.panel title="Projects" icon="hero-folder">
      <.empty_state :if={@data.projects == []} title="No public projects">
        Check back here for new projects.
      </.empty_state>
      <ul class="divide-y divide-[var(--line)]">
        <li :for={p <- @data.projects} class="space-y-2 py-4 first:pt-0 last:pb-0">
          <div class="flex flex-wrap items-baseline gap-2">
            <.text_link href={p.url}>{p.name || p.slug}</.text_link>
            <code :if={p.name} class="text-xs text-muted">{p.slug}</code>
          </div>
          <p :if={p.description} class="text-sm">{p.description}</p>
          <Releases.summary :if={p.latest_release} release={p.latest_release} />
        </li>
      </ul>
    </.panel>
    """
  end

  defp content(%{page: %{type: :project}} = assigns) do
    ~H"""
    <.header icon="hero-folder">
      {title(@page)}
      <:subtitle :if={@data.description}>{@data.description}</:subtitle>
      <:actions :if={@data.homepage_url || @data.repository_url}>
        <.button
          :if={@data.homepage_url}
          variant="ghost"
          size="sm"
          href={@data.homepage_url}
          icon="hero-arrow-top-right-on-square"
        >Homepage</.button>
        <.button
          :if={@data.repository_url}
          variant="outline"
          size="sm"
          href={@data.repository_url}
          icon="hero-code-bracket"
        >Repository</.button>
      </:actions>
    </.header>
    <div :if={@data.install_command} class="flex items-center gap-2">
      <.code_block class="min-w-0 flex-1" title="Install">
        <:line>{@data.install_command}</:line>
      </.code_block>
      <.copy_button id="copy-install" value={@data.install_command} label="Copy install command" />
    </div>
    <Releases.detail
      :if={@data.latest_release}
      release={@data.latest_release}
      latest={@data.releases_url <> "/latest"}
    />
    <Releases.history rows={@data.recent_releases} all={@data.releases_url} />
    """
  end

  defp content(%{page: %{type: :releases}} = assigns) do
    ~H"""
    <.header icon="hero-archive-box">{title(@page)}</.header>
    <Releases.history rows={@data} title="Published releases" />
    <div :if={@page.next_url} class="flex justify-end">
      <.button variant="outline" size="sm" href={@page.next_url}>Next page</.button>
    </div>
    """
  end

  defp content(%{page: %{type: :release}} = assigns) do
    ~H"""
    <.header icon="hero-tag">{title(@page)}</.header>
    <Releases.detail release={@data} />
    """
  end

  @doc "Identical, script-free error bodies across all unavailable resources."
  def error(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <title>{@status} · GoodFlows</title>
        <link rel="stylesheet" href={~p"/assets/css/app.css"} />
      </head>
      <body class="bg-base-100 text-base-content">
        <a href="#main" class="skip-link">Skip to main content</a>
        <main id="main" tabindex="-1" class="mx-auto max-w-2xl px-4 py-8">
          <.header>{@status} · {@message}</.header>
        </main>
      </body>
    </html>
    """
  end
end
