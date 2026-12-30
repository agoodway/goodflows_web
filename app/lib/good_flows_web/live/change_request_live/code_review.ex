defmodule GoodFlowsWeb.ChangeRequestLive.CodeReview do
  @moduledoc """
  The findings and report of one opened code review, inside the change
  request page (`GoodFlowsWeb.ChangeRequestLive.Show`), which names the
  review in the session.

  It loads the review after it mounts, for the signed-in member's account,
  and formats its Markdown with `GoodFlowsWeb.ScenarioMarkdown` and
  `keep_all: true`. Formatting 1 MiB can take seconds, so the findings and
  the report each show as plain text when they are not formatted in time or
  have too many lines for a browser to show formatted. A large review gets
  half a second, since the browser needs the rest of the 2 seconds in which
  it must be readable. A short one gets three times as long: the first
  review opened on a busy server, which may still be loading the formatter,
  can take most of a second.

  Findings and reports must not reach a log, and a crash report prints a
  LiveView's state. The review therefore stays out of it: the texts are a
  stream and temporary assigns, dropped once rendered, and a formatting
  error is not logged.
  """
  use GoodFlowsWeb, :live_view

  on_mount {GoodFlowsWeb.UserAuth, :require_authenticated}

  alias GoodFlows.AccountContext
  alias GoodFlows.ChangeRequests
  alias GoodFlows.CodeReviews
  alias GoodFlows.Projects
  alias GoodFlowsWeb.ScenarioMarkdown
  alias Phoenix.HTML.Engine

  @format_ms 500
  @short_format_ms 1_500
  @short_review_bytes 20_000

  # A browser needs too long for more lines than this once they are formatted,
  # even in one code block, which the server formats at once.
  @max_formatted_lines 100_000

  # What Markdown ends a line with.
  @line_ends ["\r\n", "\r", "\n"]

  # A longer report scrolls in a box of its own.
  @long_report_bytes 20_000

  # `.text-as-sent` in app.css sizes a block it has not laid out by this.
  @block_lines 200

  # A browser needs 4 seconds to lay out a million lines for screen readers,
  # so in a review with more lines than this their line ends are a character
  # that it does not break lines at.
  @max_spoken_lines 25_000

  @direction_controls ~w(\u202A \u202B \u202C \u202D \u202E \u2066 \u2067 \u2068 \u2069)

  @severities %{"blocker" => "Blocker", "should_fix" => "Should fix", "note" => "Note"}
  @confidences %{"confirmed" => "Confirmed", "plausible" => "Plausible"}

  @impl true
  def mount(_params, session, socket) do
    if connected?(socket), do: send(self(), :load)

    socket =
      socket
      |> assign(
        ref: Map.take(session, ~w(account_slug project_slug number review_id)),
        dom_id: "code-review-#{session["review_id"]}",
        status: :loading,
        plain?: false,
        findings_count: 0,
        long_report?: false,
        line_end: "\n",
        report: nil
      )
      |> stream_configure(:findings,
        dom_id: &"code-review-#{session["review_id"]}-finding-#{&1.id}"
      )
      |> stream(:findings, [])

    {:ok, socket, temporary_assigns: [report: nil]}
  end

  @impl true
  def handle_info(:load, socket) do
    case fetch(socket.assigns.current_scope.user, socket.assigns.ref) do
      {:ok, review} -> {:noreply, put_review(socket, review)}
      {:error, :not_found} -> {:noreply, assign(socket, status: :unavailable)}
    end
  end

  defp fetch(user, ref) do
    with {:ok, account} <-
           AccountContext.get_account_for_user_by_slug(user, ref["account_slug"]),
         {:ok, project} <- Projects.get_project(account, ref["project_slug"]),
         {:ok, change_request} <- ChangeRequests.get(project, ref["number"]) do
      CodeReviews.get(change_request, ref["review_id"])
    end
  end

  defp put_review(socket, review) do
    texts = Enum.flat_map(review.findings, &[&1["description"], &1["suggested_fix"]])
    all = [review.report | texts]
    [findings, report] = format([texts, [review.report]], format_ms(all))

    shown =
      (findings || texts)
      |> Enum.chunk_every(2)
      |> Enum.zip(review.findings)
      |> Enum.with_index(1)
      |> Enum.map(fn {{[description, fix], finding}, n} ->
        %{id: n, finding: finding, description: description, fix: fix}
      end)

    socket
    |> assign(
      status: :shown,
      plain?: findings == nil or report == nil,
      findings_count: length(shown),
      long_report?: byte_size(review.report) > @long_report_bytes,
      line_end: if(line_count(all) <= @max_spoken_lines, do: "\n", else: "\u2028"),
      report: %{html: report && hd(report), text: review.report}
    )
    |> stream(:findings, shown)
  end

  defp format_ms(texts) do
    bytes = for text <- texts, text != nil, reduce: 0, do: (n -> n + byte_size(text))
    if bytes <= @short_review_bytes, do: @short_format_ms, else: @format_ms
  end

  # The HTML of each list of texts, or nil for a list that takes longer than `ms`.
  defp format(lists, ms) do
    lists
    |> Enum.map(fn texts -> Task.async(fn -> to_html(texts) end) end)
    |> Task.yield_many(timeout: ms, on_timeout: :kill_task)
    |> Enum.map(fn
      {_task, {:ok, html}} -> html
      {_task, _late} -> nil
    end)
  end

  # An error could quote the text, so it is dropped and not logged.
  defp to_html(texts) do
    if line_count(texts) <= @max_formatted_lines,
      do: Enum.map(texts, &(&1 && ScenarioMarkdown.to_html(&1, keep_all: true)))
  rescue
    _error -> nil
  end

  defp line_count(texts) do
    for text <- texts, text != nil, reduce: 0 do
      n -> n + length(:binary.matches(text, @line_ends)) + 1
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <p :if={@status == :loading} class="text-sm text-muted" role="status">Loading review…</p>
    <p :if={@status == :unavailable} id={"#{@dom_id}-unavailable"} class="text-sm">
      This review could not be loaded. Reload the page to check that you still have access to this account.
    </p>
    <div :if={@status == :shown} class="space-y-4">
      <p :if={@plain?} id={"#{@dom_id}-plain"} class="text-sm text-muted">
        Some text below is shown as it was sent, because formatting it takes too long.
      </p>
      <section class="space-y-2" aria-labelledby={"#{@dom_id}-findings-title"}>
        <h3
          id={"#{@dom_id}-findings-title"}
          class="font-mono text-xs font-semibold uppercase tracking-wide text-muted"
        >
          Findings
        </h3>
        <p :if={@findings_count == 0} id={"#{@dom_id}-no-findings"} class="text-sm text-muted">
          The reviewer listed no findings.
        </p>
        <ol
          :if={@findings_count > 0}
          id={"#{@dom_id}-findings"}
          phx-update="stream"
          class="divide-y divide-base-300"
        >
          <li :for={{id, entry} <- @streams.findings} id={id} class="space-y-2 py-3 first:pt-0">
            <div class="flex flex-wrap items-center gap-2">
              <.status_badge kind={
                if entry.finding["severity"] == "blocker", do: "error", else: "neutral"
              }>
                {severity(entry.finding)}
              </.status_badge>
              <span class="text-xs text-muted">{confidence(entry.finding)}</span>
              <span
                :if={entry.finding["path"]}
                class="min-w-0 font-mono text-xs text-muted wrap-anywhere"
              >
                {location(entry.finding)}
              </span>
            </div>
            <h4 class="text-sm font-semibold wrap-anywhere">{entry.finding["title"]}</h4>
            <.sent_text text={entry.description} line_end={@line_end} />
            <div :if={entry.fix} id={"#{id}-fix"} class="space-y-1 border-l-2 border-base-300 pl-3">
              <p class="text-xs text-muted">Suggested fix</p>
              <.sent_text text={entry.fix} line_end={@line_end} />
            </div>
          </li>
        </ol>
      </section>
      <section
        class="space-y-2 border-t border-base-300 pt-3"
        aria-labelledby={"#{@dom_id}-report-title"}
      >
        <h3
          id={"#{@dom_id}-report-title"}
          class="font-mono text-xs font-semibold uppercase tracking-wide text-muted"
        >
          Report
        </h3>
        <p :if={@long_report?} id={"#{@dom_id}-long"} class="text-sm text-muted">
          This report is long. Scroll inside the box to read all of it.
        </p>
        <div
          id={"#{@dom_id}-report"}
          class={@long_report? && "max-h-[36rem] overflow-y-auto rounded border border-base-300 p-3"}
          role={@long_report? && "region"}
          tabindex={@long_report? && "0"}
          aria-labelledby={@long_report? && "#{@dom_id}-report-title"}
        >
          <.sent_text text={@report.html || @report.text} line_end={@line_end} />
        </div>
      </section>
    </div>
    """
  end

  attr :text, :any, required: true, doc: "sanitized HTML, or the text to show as it was sent"
  attr :line_end, :string, required: true, doc: "ends a line of the copy for screen readers"

  defp sent_text(%{text: {:safe, _html}} = assigns) do
    ~H"""
    <div class="scenario-markdown">{@text}</div>
    """
  end

  # The browser skips the blocks out of view, and Chrome leaves what it skips
  # out of the accessibility tree. A second copy of the text, which nobody
  # sees, is therefore what a screen reader reads.
  defp sent_text(assigns) do
    assigns = assign(assigns, blocks: blocks(assigns.text))

    ~H"""
    <div class="relative">
      <div class="text-as-sent" aria-hidden="true">{shown(@blocks)}</div>
      <div class="text-as-sent-spoken sr-only">{spoken(@blocks, @line_end)}</div>
    </div>
    """
  end

  # A browser takes seconds to lay out half a million lines, so the text is
  # cut into blocks it can skip until they are scrolled into view. A list of
  # half a million lines takes a quarter of a second to build, so the text is
  # cut at the positions of its line ends.
  defp blocks(text) do
    text = String.replace(text, ["\r\n", "\r"], "\n")

    {blocks, last} =
      text
      |> :binary.matches("\n")
      |> Enum.drop(@block_lines - 1)
      |> Enum.take_every(@block_lines)
      |> Enum.map_reduce(0, fn {at, 1}, from -> {escape(text, from, at), at + 1} end)

    blocks ++ [escape(text, last, byte_size(text))]
  end

  defp escape(text, from, to),
    do: text |> binary_part(from, to - from) |> Engine.html_escape() |> IO.iodata_to_binary()

  # Not comprehensions in the template, whose items LiveView would keep in
  # its state.
  defp shown(blocks), do: {:safe, for(block <- blocks, do: ["<div>", block, "\n</div>"])}

  # app.css shows the attribute as the paragraph's text, which the browser's
  # search and a copied selection leave out: they find the text once. Chrome
  # names it in the order it is drawn, so it is drawn left to right, which the
  # characters that set a direction would undo.
  defp spoken(blocks, line_end) do
    controls = :binary.compile_pattern(@direction_controls)

    copies =
      for block <- blocks do
        copy = block |> String.replace(controls, "") |> String.replace("\n", line_end)
        [~s(<p data-text="), copy, ~s("></p>)]
      end

    {:safe, copies}
  end

  defp severity(finding), do: Map.fetch!(@severities, finding["severity"])
  defp confidence(finding), do: Map.fetch!(@confidences, finding["confidence"])

  defp location(%{"path" => path, "line" => line}), do: "#{path}:#{line}"
  defp location(%{"path" => path}), do: path
end
