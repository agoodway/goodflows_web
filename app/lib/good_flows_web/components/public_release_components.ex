defmodule GoodFlowsWeb.PublicReleaseComponents do
  @moduledoc """
  Public release views. The account index and history share summary/1;
  the project and history pages share history/1; the project highlight
  and version page share detail/1.
  """
  use Phoenix.Component

  import GoodFlowsWeb.ChangeRequestComponents, only: [format_time: 1]
  import GoodFlowsWeb.CoreComponents
  import GoodFlowsWeb.ReleaseComponents, only: [format_bytes: 1]
  alias GoodFlowsWeb.ScenarioMarkdown

  @doc "Linked release and publication metadata."
  attr :release, :map, required: true

  def summary(assigns) do
    ~H"""
    <div class="flex flex-wrap items-baseline justify-between gap-2 font-mono text-xs">
      <.text_link href={@release.url}>{@release.version}</.text_link>
      <span class="text-muted">{format_time(@release.published_at)}</span>
    </div>
    <div class="mt-1 flex items-baseline justify-between gap-2 font-mono text-xs text-muted">
      <code class="break-all">{@release.commit}</code>
      <span class="shrink-0">{files_label(@release.file_count)}</span>
    </div>
    """
  end

  defp files_label(1), do: "1 file"
  defp files_label(count), do: "#{count} files"

  @doc "Chronological history on a project or releases page."
  attr :rows, :list, required: true
  attr :title, :string, default: "Recent releases"
  attr :all, :string, default: nil

  def history(assigns) do
    ~H"""
    <.panel title={@title} icon="hero-clock">
      <:actions :if={@all}>
        <.button href={@all} size="sm" variant="ghost">All releases</.button>
      </:actions>
      <ol class="divide-y divide-[var(--line-soft)]">
        <li :for={r <- @rows} class="py-3 first:pt-0 last:pb-0"><.summary release={r} /></li>
      </ol>
      <p :if={@rows == []} class="text-sm text-muted">No releases published yet.</p>
    </.panel>
    """
  end

  @doc "Published details with sanitized notes and downloadable files."
  attr :release, :map, required: true
  attr :latest, :string, default: nil

  def detail(assigns) do
    ~H"""
    <.panel title={if @latest, do: "Latest release", else: "Release details"} icon="hero-archive-box">
      <:actions :if={@latest}>
        <.button href={@latest} size="sm" variant="ghost">View latest</.button>
      </:actions>
      <div class="flex flex-wrap items-baseline justify-between gap-2">
        <code class="font-semibold"><.text_link href={@release.url}>{@release.version}</.text_link></code>
        <span class="font-mono text-xs text-muted">{format_time(@release.published_at)}</span>
      </div>
      <p class="mt-1 text-xs text-muted">Commit <code class="break-all">{@release.commit}</code></p>
      <div
        :if={@release.notes != ""}
        class="scenario-markdown mt-4 border-t border-[var(--line-soft)] pt-4"
      >
        {ScenarioMarkdown.to_html(@release.notes, only_scheme_links: true)}
      </div>
      <div :if={@release.files != []} class="mt-4">
        <.table id="release-files" rows={@release.files}>
          <:col :let={file} label="Download">
            <span class="break-all font-mono text-xs">
              <.text_link href={file.download_url} aria-label={"Download #{file.name}"}>
                <.icon name="hero-arrow-down-tray" class="size-4" /> {file.name}
              </.text_link>
            </span>
            <div class="mt-1 break-all font-mono text-xs text-muted">{file.content_type}</div>
          </:col>
          <:col :let={file} label="Bytes" class="font-mono text-xs">{format_bytes(file.size)}</:col>
          <:col :let={file} label="SHA-256">
            <code class="break-all text-xs">{file.sha256}</code>
          </:col>
        </.table>
      </div>
    </.panel>
    """
  end
end
