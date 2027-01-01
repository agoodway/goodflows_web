defmodule GoodFlowsWeb.ChangeRequestLive.Show do
  @moduledoc """
  One change request: its verdict and why, the review packet at the
  current head with open tasks, the evidence at the head, the merge status
  and the state history. Every account member can view it.

  Below the evidence summary, the QA scenarios panel shows each scenario
  set the verdict graded, with each scenario's result from the run grading
  used, the decisions on the set, and the change request's verify runs
  with why each counts or not (`GoodFlows.ChangeRequests.verify_runs/2`).
  The evidence panel lists each required workflow with its state from the
  verdict's `workflow_evidence`: an `unqualified` one has a neutral badge
  and says why (`GoodFlows.ChangeRequests.Rules.unqualified_message/1`),
  and each links to the run the gate was judged on. A verdict with
  `resolution_workflow_evidence` lists those apart, on the merge
  resolution.
  The workflow runs panel shows one clean run per workflow at the
  verdict's head, the counted run for a required workflow. A merged or
  closed change request shows them from its stored verdict, marked as
  frozen, with only `Counts` or `Not counted` for verify runs.

  The verdict panel shows one summary line per outcome, blocked first, in
  the plain words of `GoodFlowsWeb.ChangeRequestLive.ReasonText`, and a
  closed list with one sentence per reason. On a `draft` or `open` change
  request, the needs-review line counts review items by kind, each count
  linking to its group of review items, which are grouped by kind with
  each item's subject, and the list holds the reasons no item holds. A
  merged change request summarizes every reason at merge the same way,
  except at a `mergeable` merge, where the cleared needs-review reasons
  fold into one `Review cleared before merge` line. The needs-review
  line carries a `Cleared` badge once every review item is cleared. When
  the stored verdict of a `draft` or `open` change request is `blocked`
  with `review.requested_changes` above 0, the panel first says a reviewer
  asked for changes on that many items and links to each item with a
  current `request_change` or `reject` answer.

  On a `draft` or `open` change request, a member answers review items
  here (`GoodFlows.Review.answer/4` with a `dashboard` actor). The answer
  is bound to the head the page showed. Approve is a split button
  (`split_button/1`): its main part approves at once with no note, its
  menu opens the answer dialog to approve with a note. An item approved
  at the head offers Unapprove instead, which withdraws the approval at
  once (`GoodFlows.Review.withdraw/4`); set approval and weakened diff
  items offer none. A question chosen at the head offers Withdraw choice
  in place of Choose the same way. A carried answer (channel `carried`)
  shows the time the person gave the original answer and says it was
  carried from the short head it came from. An item with no answer at the
  head reads "Needs an answer". The `diff_only_set` and `unproven_claim` items (`@confirm_kinds`)
  explain what the reviewer decides in place of the reason message, on the
  card and in the answer dialog, and name their answers after it: Confirm
  for `approve`, Withdraw confirmation for Unapprove, and Ask for more
  scenarios or stronger proof for `request_change`. The claim item lists
  the head's changed files on request (`changed_files_open?`); its paths
  are read from the Git facts only while the list is open, and it stays
  open across refreshes. Actions a member may not take,
  under the policy's `scenarios.approver` or, for the project's
  orchestrator, `orchestrator.answer_reviews`, are hidden with the reason
  in their place, and the domain refuses them anyway. The orchestrator's
  limit does not cover withdrawing, so Unapprove and Withdraw choice stay
  beside that reason. On the QA panel, a
  member those rules allow approves or rejects the intent set version
  shown from a popover, bound to its digest
  (`GoodFlows.ScenarioSets.decide/5` with no key, channel `dashboard`).

  Each scenario row has a toggle that opens a details row: the scenario's
  section of the set file (`GoodFlows.ScenarioSets.Sections`), rendered
  with `GoodFlowsWeb.ScenarioMarkdown` only when its digest matches, and
  from the run the row's result came from, the failed step, reason and
  evidence, each linking to `GoodFlowsWeb.VerifyRunArtifactController`
  unless expired. Open rows are kept in `open_scenarios`. Image evidence
  shows as a strip of thumbnails and the rest as a grid of files. A
  thumbnail or a file with a preview (`EvidencePreview.kind/1`) opens the
  `lightbox`, which steps through that scenario's images, then its files.
  A text file's start is read from the object store when it is shown and
  renders escaped, never as HTML.

  A member approves every unanswered `unmapped_area` or `undriven_feature`
  item at once from its group (`GoodFlows.Review.approve_all/5`); the list
  in its dialog is fixed when it opens.

  An item with an `earlier_answer` in the packet shows it below the
  current answer: who gave it, its short head, answer, option and note,
  what changed since (`changed_since`) and whether the item itself
  changed (`content_changed`). A re-applicable item offers its own
  re-apply, and the review panel offers a bulk re-apply of the items whose
  paths are known unchanged and whose content did not change. Both open a
  dialog whose list is fixed when it opens, and confirming calls
  `GoodFlows.Review.reapply/3` with a `dashboard` actor at the head the
  page showed. A re-applied answer says whose answer it re-applied, from
  which short head.

  Builders' questions (`GoodFlows.OrchestratorDecisions`) show below the
  review items in every state of the change request, open ones first, each
  with its risk and its answer, and the merge approval shows in the merge
  panel under its original author. On an active change request, an
  approval that no longer counts under the current policy
  (`OrchestratorDecisions.merge_approval_standing/2`), such as one from a
  former orchestrator, says why and that a person's merge approval is
  needed. The page offers no control for either. Their texts come from API
  keys: they render as plain text, and long ones scroll in their own box.

  The code reviews panel lists every review (`GoodFlows.CodeReviews.list_at/2`)
  in every state of the change request, newest first, with whether it
  covers the current head. The outcome is colored only on a review that
  does, so an older `Ship` does not look current. An open review's findings
  and report are read and rendered by a LiveView of its own,
  `GoodFlowsWeb.ChangeRequestLive.CodeReview`: this process never holds
  them, so its crash reports cannot either, and it answers clicks while a
  long report is formatted. `open_reviews` holds each review opened so far
  and whether it is open now. The rows are a stream, in which the details
  of a review are an item of their own, sent when it is first opened: a new
  review then goes on top without moving the rows below it, which would drop
  keyboard focus and scroll an open report back to its top. A `code_review`
  item shows the outline of its review and links to its row, which the link
  also opens.

  The page reloads 500 ms after a project event, keeping an open answer
  or bulk dialog, the open scenario rows and the open reviews. It first
  checks that the user is still a member of the account and otherwise
  sends them to `/dashboard`. It subscribes before its first read, so no
  event after that read is lost.

  One statement reads the change request with its verdict
  (`GoodFlows.ChangeRequests.get_with_verdict/2`), and the coverage of the
  reviews is worked out for that head, target branch and policy version, so
  they always agree. What is stored while the page loads is also an event,
  which reloads the page.
  """
  use GoodFlowsWeb, :live_view

  alias GoodFlowsWeb.ArchivedProject
  alias GoodFlowsWeb.Breadcrumbs

  import GoodFlowsWeb.ChangeRequestComponents
  import GoodFlowsWeb.WorkflowRunComponents

  alias GoodFlows.Accounts
  alias GoodFlows.ChangeRequests
  alias GoodFlows.ChangeRequests.Rules
  alias GoodFlows.CodeReviews
  alias GoodFlows.MergeLeases
  alias GoodFlows.OrchestratorDecisions
  alias GoodFlows.ProjectEvents
  alias GoodFlows.Projects
  alias GoodFlows.Repo
  alias GoodFlows.Review
  alias GoodFlows.Review.{Items, Packet}
  alias GoodFlows.ReviewPolicies
  alias GoodFlows.ReviewPolicies.Orchestrator
  alias GoodFlows.ScenarioSets
  alias GoodFlows.ScenarioSets.Decision
  alias GoodFlows.ScenarioSets.Sections
  alias GoodFlows.StoredChanges
  alias GoodFlows.VerifyRuns
  alias GoodFlows.WorkflowRuns
  alias GoodFlowsWeb.ChangeRequestLive.CodeReview
  alias GoodFlowsWeb.ChangeRequestLive.EvidencePreview
  alias GoodFlowsWeb.ChangeRequestLive.ReasonText
  alias GoodFlowsWeb.ScenarioMarkdown

  @refresh_ms 500

  @kinds %{
    "scenario_set_approval" => "Scenario set approval",
    "diff_only_set" => "Confirm scenarios written with the change",
    "diff_set_weakened" => "Weakened diff set",
    "failed_scenario" => "Failed scenario",
    "not_run" => "Scenario not run",
    "spec_gap" => "Spec gap",
    "one_way_door" => "One-way door",
    "unproven_claim" => "Check a claim yourself",
    "open_item" => "Open item",
    "question" => "Question",
    "sensitive_path" => "Sensitive path",
    "size" => "Size",
    "unmapped_area" => "No feature for changed files",
    "undriven_feature" => "No verification run for changed features",
    "merge_conflict_resolved" => "Resolved merge conflict",
    "code_review" => "Code review"
  }

  @kind_explainers %{
    "merge_conflict_resolved" =>
      "The merge resolved a conflict in files that need a person: they match a review pattern or sit in a feature a counted verification run drove. Read these files in the resolved merge commit, then approve the resolution or request a change.",
    "unmapped_area" =>
      "No feature's paths match these files, so no verification run covers them. Approve a file that needs no feature, or add it to a feature's paths and sync the feature index.",
    "undriven_feature" =>
      "A file in each of these features changed, but no counted verification run drove the feature and passed."
  }

  @answer_labels %{
    "approve" => "Approve",
    "reject" => "Reject",
    "request_change" => "Request change",
    "choose" => "Choose"
  }

  # The kinds that name their own answers and explain themselves on the
  # card instead of showing the verdict reason's message.
  @confirm_kinds ~w(diff_only_set unproven_claim)

  # What each proof level means, in order from weakest.
  @proof_meanings [
    {"stated", "only said"},
    {"pointed", "cites a line to read"},
    {"walked", "steps through why the failure cannot happen"},
    {"ran", "a command or test showed it"}
  ]

  # What the policy wants when its minimum is each level.
  @proof_wanted %{
    "stated" => "a statement of the claim",
    "pointed" => "a line to read that shows it",
    "walked" => "a walk-through of why the failure cannot happen",
    "ran" => "a command or test that showed it"
  }

  @approval_kinds ~w(scenario_set_approval diff_set_weakened)

  @run_marks %{
    counts: "Counts",
    not_counted: "Not counted",
    uploading: "Still uploading",
    dirty: "Dirty tree",
    merge_result: "Merge-result run",
    older_version: "Older set version",
    intent_not_approved: "Intent set not approved",
    diff_not_at_head: "Diff set does not name the head",
    no_git_facts: "No Git facts at the head",
    commit_not_counted: "Commit does not count at the head"
  }

  @review_outcomes %{"ship" => "Ship", "fix_first" => "Fix first", "dont_ship" => "Don't ship"}

  @results %{"passed" => "Passed", "failed" => "Failed", "not_run" => "Not run"}

  # Refused while the project is archived (`GoodFlowsWeb.ArchivedProject`).
  @write_events ~w(approve unapprove open_answer submit_answer open_bulk submit_bulk
                   open_reapply submit_reapply decide_set)

  @impl true
  def mount(%{"slug" => slug, "number" => number}, _session, socket) do
    account = socket.assigns.current_account
    projects = ~p"/dashboard/accounts/#{account.slug}/projects"

    with {:project, {:ok, project}} <- {:project, Projects.get_project(account, slug)},
         {:ok, number} <- parse_number(number),
         :ok <- subscribe(socket, project),
         {:ok, change_request} <- ChangeRequests.get_with_verdict(project, number) do
      {:ok,
       socket
       |> assign(
         page_title: "##{number} · #{project.slug}",
         active_nav: :projects,
         project: project,
         number: number,
         breadcrumbs: [
           %{label: "Dashboard", to: ~p"/dashboard/accounts/#{account.slug}"},
           %{label: "Projects", to: projects},
           Breadcrumbs.project(account, project),
           %{
             label: "Change requests",
             to: ~p"/dashboard/accounts/#{account.slug}/projects/#{project.slug}/change-requests"
           },
           %{label: "##{number}"}
         ],
         refresh_scheduled: false,
         dialog: nil,
         answer_form: nil,
         bulk: nil,
         bulk_form: nil,
         reapply: nil,
         set_form: set_form(),
         open_scenarios: MapSet.new(),
         open_reviews: %{},
         changed_files_open?: false,
         lightbox: nil,
         code_reviews: []
       )
       |> ArchivedProject.guard(@write_events)
       |> stream_configure(:code_review_rows, dom_id: &review_row_id/1)
       |> stream(:code_review_rows, [])
       |> load(change_request)}
    else
      {:project, {:error, :not_found}} ->
        {:ok, socket |> put_flash(:error, "Project not found") |> push_navigate(to: projects)}

      {:error, _not_found} ->
        {:ok,
         socket |> put_flash(:error, "Change request not found") |> push_navigate(to: projects)}
    end
  end

  defp subscribe(socket, project) do
    if connected?(socket),
      do: Phoenix.PubSub.subscribe(GoodFlows.PubSub, ProjectEvents.topic(project.id)),
      else: :ok
  end

  defp parse_number(number) do
    case Integer.parse(number) do
      {n, ""} when n > 0 -> {:ok, n}
      _other -> {:error, :not_found}
    end
  end

  defp load(socket, change_request) do
    %{current_scope: scope, current_account: account} = socket.assigns
    loaded = ChangeRequests.load(change_request)
    change_request = loaded.change_request
    active? = ChangeRequests.require_active(change_request) == :ok
    rights = rights(change_request, Accounts.get_account_user(scope.user, account))

    {packet, tasks} =
      if active? and loaded.verdict do
        {:ok, tasks} = Review.list_tasks(change_request, %{"state" => "open"})
        {Review.packet(change_request), tasks}
      else
        {nil, []}
      end

    lease = if active?, do: MergeLeases.held(change_request)
    merge_approval = OrchestratorDecisions.merge_approval(change_request)
    policy_version = loaded.verdict && loaded.verdict.policy_version

    socket
    |> assign(
      change_request: change_request,
      loaded: loaded,
      active?: active?,
      rights: rights,
      packet: packet,
      tasks: tasks,
      questions: OrchestratorDecisions.questions(change_request),
      merge_approval: merge_approval,
      merge_standing:
        merge_approval &&
          OrchestratorDecisions.merge_approval_standing(change_request, merge_approval),
      lease: lease && Repo.preload(lease, :api_key),
      resolution_commit: resolution_commit(change_request),
      claims: Packet.claims(change_request),
      emails: Accounts.member_emails(account),
      user_emails: Accounts.member_emails_by_user(account),
      change_stored?:
        change_request.change_id != nil and
          StoredChanges.stored_ids(socket.assigns.project, [change_request.change_id]) != [],
      evidence: evidence(socket.assigns.project, change_request, loaded.verdict, active?),
      changed_files: changed_files(socket.assigns[:changed_files_open?], change_request, packet)
    )
    |> put_code_reviews(CodeReviews.list_at(change_request, policy_version))
  end

  # Only new and changed reviews are sent to the page. The new ones are the
  # newest, so they come first in `reviews` and go on top in that order.
  defp put_code_reviews(socket, reviews) do
    shown = Map.new(socket.assigns.code_reviews, &{&1.review_id, &1})
    socket = assign(socket, code_reviews: reviews)

    reviews
    |> Enum.reject(&(shown[&1.review_id] == &1))
    |> Enum.reduce(socket, &put_review_row(&2, &1, false))
  end

  defp set_review_open(socket, id, open?) do
    %{open_reviews: open, code_reviews: reviews} = socket.assigns
    review = Enum.find(reviews, &(&1.review_id == id))

    if review do
      socket
      |> assign(open_reviews: Map.put(open, id, open?))
      |> put_review_row(review, false)
      |> put_review_row(review, true)
    else
      socket
    end
  end

  # A review gets its details row when it is first opened, so that a long
  # list stays small. The row is hidden and empty while the review is closed
  # again: deleting it from the stream would leave the LiveView in it
  # running, and it would not load when opened again.
  defp put_review_row(socket, review, details?) do
    %{open_reviews: open, code_reviews: reviews} = socket.assigns
    row = %{review: review, open?: open[review.review_id] == true, details?: details?}

    above = Enum.take_while(reviews, &(&1.review_id != review.review_id))
    details_above = Enum.count(above, &is_map_key(open, &1.review_id))
    at = length(above) + details_above + if(details?, do: 1, else: 0)

    stream_insert(socket, :code_review_rows, row, at: at)
  end

  defp review_row_id(%{review: review, details?: true}),
    do: "code-review-#{review.review_id}-details"

  defp review_row_id(%{review: review}), do: "code-review-#{review.review_id}"

  defp review_row_class(%{details?: true, open?: true}), do: "data-table-details"
  defp review_row_class(%{details?: true}), do: "data-table-details hidden"
  defp review_row_class(_row), do: "scroll-mt-24"

  # What decides whether the signed-in member may answer an item here:
  # the approver rule and, for the project's orchestrator, its limits.
  defp rights(change_request, membership) do
    %{
      membership: membership,
      approver:
        ReviewPolicies.compiled(change_request.project_id).effective["scenarios"]["approver"],
      may_approve?: membership && ScenarioSets.check_approver(change_request, membership) == :ok,
      orchestrator: membership && Orchestrator.for_member(change_request.project_id, membership)
    }
  end

  # The diff files of the head the packet shows, read only while the
  # changed files list on the claim item is open.
  defp changed_files(true, change_request, %{head: head}) when head != nil do
    case ChangeRequests.get_git_facts(change_request, head) do
      {:ok, facts} -> facts.document["diff"]["files"] || []
      {:error, :not_found} -> []
    end
  end

  defp changed_files(_open?, _change_request, _packet), do: nil

  defp evidence(_project, _change_request, nil, _active?), do: nil

  defp evidence(project, change_request, verdict, active?) do
    frozen_at = if active?, do: nil, else: verdict.computed_at

    runs =
      change_request
      |> ChangeRequests.verify_runs(frozen_at)
      |> Enum.map(&Map.put(&1, :mark, run_mark(&1, verdict, active?)))

    sets = scenario_sets(verdict)

    run_ids =
      for {_source, set} <- sets,
          row <- set["scenarios"] || [],
          row["run_id"],
          uniq: true,
          do: row["run_id"]

    details = VerifyRuns.scenario_details(project, run_ids)

    %{
      sets:
        for({source, set} <- sets, do: set_evidence(change_request, source, set, runs, details)),
      runs: runs,
      workflows: workflow_rows(project, verdict, frozen_at)
    }
  end

  defp run_mark(%{explanation: explanation}, _verdict, true), do: explanation

  defp run_mark(run, verdict, false),
    do: if(run.run_id in counted_runs(verdict), do: :counts, else: :not_counted)

  defp set_evidence(change_request, source, set, runs, details) do
    version =
      case ScenarioSets.get_version(change_request, source, set["version"]) do
        {:ok, version} -> Repo.preload(version, :api_key)
        {:error, :not_found} -> nil
      end

    rows = set["scenarios"] || []
    run_id = Enum.find_value(rows, & &1["run_id"])

    %{
      source: source,
      set: set,
      version: version,
      rows: rows,
      names: names(version),
      sections: sections(version),
      details: details,
      decisions: ScenarioSets.decisions(change_request, set["digest"]),
      run_id: run_id,
      run: run_id && Enum.find(runs, &(&1.run_id == run_id))
    }
  end

  defp names(nil), do: %{}

  defp names(version),
    do: Map.new(version.front_matter["scenarios"] || [], &{&1["id"], &1["name"]})

  defp sections(nil), do: %{}
  defp sections(version), do: Sections.split(version.content, version.sections || [])

  defp workflow_rows(_project, %{head: nil}, _frozen_at), do: []

  defp workflow_rows(project, verdict, frozen_at) do
    required = (verdict.inputs || %{})["required_workflows"] || %{}
    assessments = (verdict.inputs || %{})["workflow_evidence"] || %{}
    latest = WorkflowRuns.latest_clean_by_workflow(project, verdict.head, frozen_at)
    required_rows(project, required, assessments, latest) ++ other_rows(required, latest)
  end

  defp required_rows(project, required, assessments, latest) do
    counted_ids = required |> Map.values() |> Enum.reject(&is_nil/1)
    not_latest_ids = counted_ids -- Enum.map(latest, & &1.run_id)

    by_id =
      Map.new(latest ++ WorkflowRuns.summaries(project, not_latest_ids), &{&1.run_id, &1})

    for {name, run_id} <- Enum.sort(required),
        do: %{
          workflow: name,
          required: true,
          run: run_id && by_id[run_id],
          state: (assessments[name] || %{})["state"],
          detail: (assessments[name] || %{})["detail"]
        }
  end

  defp other_rows(required, latest) do
    for run <- latest,
        not Map.has_key?(required, run.workflow),
        do: %{workflow: run.workflow, required: false, run: run, state: nil, detail: nil}
  end

  @impl true
  def render(assigns) do
    assigns =
      assign(assigns,
        shown: shown_verdict(assigns.change_request, assigns.loaded.verdict),
        subject_context: subject_context(assigns),
        item_groups: item_groups(assigns.packet),
        bulk_reapply: bulk_reapply_items(assigns.packet, assigns.rights)
      )

    assigns =
      assign(assigns,
        verdict_summary:
          verdict_summary(
            assigns.shown,
            assigns.packet,
            Map.merge(assigns.subject_context, %{
              merged?: assigns.change_request.state == "merged",
              leased?: assigns.lease != nil,
              head: assigns.shown && assigns.shown.head,
              target: assigns.change_request.target_branch,
              claims: assigns.claims,
              evidence?: assigns.evidence != nil
            })
          ),
        summary: Enum.reject(assigns.item_groups, &(&1.kind == "scenario_set_approval")),
        requested: requested_changes(assigns)
      )

    assigns =
      assign(
        assigns,
        :summary_cleared?,
        Enum.all?(assigns.summary, &(&1.cleared == length(&1.items)))
      )

    ~H"""
    <div class="space-y-4 lg:space-y-6">
      <.header icon="hero-arrows-right-left">
        <span class="font-mono text-muted">#{@change_request.number}</span>
        <span id="change-request-title" class="break-words">{@change_request.title}</span>
        <:subtitle>
          <span class="inline-flex flex-wrap items-center gap-2">
            <.state_badge state={@change_request.state} />
            <span :if={@shown && @active?} id="header-verdict">
              <.verdict_badge state={@shown.state} draft={@change_request.state == "draft"} />
            </span>
            <span class="inline-flex flex-wrap items-center gap-1">
              <.tag>{@change_request.source_branch}</.tag>
              <span aria-hidden="true">→</span>
              <span class="sr-only">into</span>
              <.tag>{@change_request.target_branch}</.tag>
            </span>
          </span>
        </:subtitle>
        <:actions :if={@change_request.change_id && @change_stored?}>
          <.button
            id="header-change-link"
            navigate={change_path(@current_account, @project, @change_request.change_id)}
            size="sm"
            icon="hero-document-duplicate"
          >
            Open change
          </.button>
        </:actions>
      </.header>

      <div
        :if={@change_request.state == "merged" and @change_request.merged_without_mergeable_verdict}
        id="merged-unmergeable-notice"
      >
        <.notice kind="warning">
          Merged without a mergeable verdict. The verdict at merge was <strong>{verdict_label(@change_request.merged_verdict_state)}</strong>.
        </.notice>
      </div>

      <.panel
        id="verdict-panel"
        title={if @change_request.state == "merged", do: "Verdict at merge", else: "Verdict reasons"}
        icon="hero-scale"
      >
        <%= cond do %>
          <% @change_request.state == "closed" -> %>
            <p class="text-sm text-muted">
              A closed change request has no current verdict.
            </p>
          <% @shown == nil -> %>
            <p id="verdict-not-computed" class="text-sm text-muted">
              The verdict has not been computed.
            </p>
          <% true -> %>
            <div
              :if={@requested}
              id="requested-changes"
              class="mb-3 space-y-1 border-b border-base-300 pb-3"
            >
              <div class="flex flex-wrap items-center gap-2">
                <.verdict_badge state="blocked" />
                <span class="text-sm">
                  A reviewer asked for changes on {@requested.count} {if @requested.count == 1,
                    do: "item",
                    else: "items"}. Merging waits until those items are approved or a new head is reported.
                </span>
              </div>
              <ul id="requested-changes-items" class="space-y-1 text-sm">
                <li :for={item <- @requested.items} class="break-words">
                  <.link
                    href={"##{item_dom_id(item)}"}
                    class="underline decoration-base-300 underline-offset-2 hover:decoration-current"
                  >
                    {kind_label(item.kind)}
                  </.link>
                  <span class="text-muted">· {state_label(item)}</span>
                </li>
              </ul>
            </div>
            <p :if={@shown.reasons == []} id="no-reasons" class="text-sm">
              {if @change_request.state == "merged",
                do: "Nothing blocked the merge",
                else: "Nothing blocks merging"}{if @shown.head,
                do: " at commit #{short_sha(@shown.head)}"}.
            </p>
            <div :if={@verdict_summary.lines != []} id="verdict-lines">
              <div
                :for={line <- @verdict_summary.lines}
                :if={verdict_phrases(line, @summary) != []}
                id={"verdict-line-#{line.outcome}"}
                data-outcome={line.outcome}
                class="flex flex-wrap items-center gap-x-2 gap-y-1 border-b border-base-300 py-2 text-sm first:pt-0 last:border-b-0 last:pb-0"
              >
                <.status_badge
                  :if={line.outcome == "needs_review" and @summary != [] and @summary_cleared?}
                  kind="primary"
                >
                  Cleared
                </.status_badge>
                <.verdict_badge
                  :if={!(line.outcome == "needs_review" and @summary != [] and @summary_cleared?)}
                  state={line.outcome}
                />
                <%= for {entry, i} <- Enum.with_index(verdict_phrases(line, @summary)) do %>
                  <span :if={i > 0} aria-hidden="true" class="text-muted">·</span>
                  <.link
                    :if={entry.href}
                    id={entry[:id]}
                    href={entry.href}
                    class="underline decoration-base-300 underline-offset-2 hover:decoration-current"
                  >
                    {entry.text}
                  </.link>
                  <span :if={!entry.href} id={entry[:id]}>{entry.text}</span>
                <% end %>
                <span
                  :if={line.outcome == "needs_review" and @summary != []}
                  id="summary-cleared"
                  class="font-mono text-xs text-muted"
                >
                  · {cleared(@loaded.verdict)}
                </span>
              </div>
            </div>
            <div
              :if={@verdict_summary.cleared != []}
              id="cleared-at-merge"
              class={[
                "flex flex-wrap items-center gap-x-2 gap-y-1 text-sm",
                @verdict_summary.lines != [] && "mt-2 border-t border-base-300 pt-2"
              ]}
            >
              <.status_badge kind="primary">Cleared</.status_badge>
              <span>Review cleared before merge:</span>
              <%= for {entry, i} <- Enum.with_index(@verdict_summary.cleared) do %>
                <span :if={i > 0} aria-hidden="true" class="text-muted">·</span>
                <span>{entry.text}</span>
              <% end %>
              <span :if={@loaded.verdict} class="font-mono text-xs text-muted">
                · {cleared(@loaded.verdict)}
              </span>
            </div>
            <details
              :if={@verdict_summary.sentences != []}
              id="reason-details"
              phx-mounted={JS.ignore_attributes(["open"])}
              class="group mt-2 border-t border-base-300 pt-3"
            >
              <summary class="flex cursor-pointer list-none items-center gap-1 rounded-sm text-sm text-muted hover:text-base-content focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary">
                <.icon
                  name="hero-chevron-right-mini"
                  class="size-4 transition-transform group-open:rotate-90"
                />
                {if @change_request.state == "merged",
                  do: "Every reason at merge",
                  else: "Why it cannot merge yet"} ({length(@verdict_summary.sentences)})
              </summary>
              <ol id="reasons" class="mt-2 space-y-2 pl-5 text-sm">
                <li
                  :for={{sentence, index} <- Enum.with_index(@verdict_summary.sentences)}
                  id={"reason-#{index}"}
                  data-rule={sentence.rule}
                  class="break-words"
                >
                  {sentence.text}
                  <.link
                    :if={sentence.link}
                    href={sentence.link.href}
                    class="ml-1 underline decoration-base-300 underline-offset-2 hover:decoration-current"
                  >
                    {sentence.link.label}
                  </.link>
                </li>
              </ol>
            </details>
            <p class="mt-4 font-mono text-xs text-muted">
              <.link
                id="verdict-policy-link"
                navigate={
                  ~p"/dashboard/accounts/#{@current_account.slug}/projects/#{@project.slug}/review-policy?#{%{version: @shown.policy_version}}"
                }
                class="underline decoration-base-300 underline-offset-2 hover:decoration-current"
              >
                Policy version {@shown.policy_version}
              </.link>
              <span :if={@shown.computed_at}>· computed {format_time(@shown.computed_at)}</span>
              <span :if={@change_request.state == "merged"}>· at merge</span>
            </p>
        <% end %>
      </.panel>

      <.panel :if={@packet} id="review-panel" title="Review items" icon="hero-check-badge">
        <:actions>
          <span id="review-cleared" class="font-mono text-xs text-muted">
            {cleared(@loaded.verdict)}
          </span>
          <.button
            :if={@bulk_reapply != [] and !@project_archived?}
            id="bulk-reapply"
            type="button"
            variant="outline"
            size="sm"
            phx-click="open_reapply"
            aria-label={"Re-apply the earlier answers of #{plural_count(length(@bulk_reapply), "item", "items")} whose files and content are unchanged"}
          >
            Re-apply {length(@bulk_reapply)} unchanged…
          </.button>
        </:actions>
        <p :if={@packet.items == []} id="no-items" class="text-sm text-muted">
          Nothing at this head needs a person.
        </p>
        <div :if={@packet.items != []} class="space-y-4">
          <section
            :for={group <- @item_groups}
            id={"review-group-#{group.kind}"}
            data-kind={group.kind}
            class="scroll-mt-24 space-y-3 border-b border-base-300 pb-4 last:border-b-0 last:pb-0"
          >
            <div class="flex flex-wrap items-center gap-2">
              <h3 class="font-mono text-xs font-semibold uppercase tracking-wide">
                {kind_label(group.kind)}
              </h3>
              <span
                :if={group.message && !kind_explainer(group.kind) && !confirm_kind?(group.kind)}
                class="break-words text-sm text-muted"
              >
                {group.message}
              </span>
              <span class="ml-auto inline-flex flex-wrap items-center gap-2">
                <span
                  id={"review-group-#{group.kind}-cleared"}
                  class="font-mono text-xs text-muted"
                >
                  {group.cleared} of {length(group.items)} cleared
                </span>
                <.button
                  :if={!@project_archived? && bulk_items(group, @rights) != []}
                  id={"bulk-#{group.kind}"}
                  type="button"
                  variant="outline"
                  size="sm"
                  phx-click="open_bulk"
                  phx-value-kind={group.kind}
                >
                  Approve all {length(bulk_items(group, @rights))}…
                </.button>
              </span>
            </div>
            <p
              :if={kind_explainer(group.kind)}
              id={"review-group-#{group.kind}-explainer"}
              class="text-sm text-muted"
            >
              {kind_explainer(group.kind)}
            </p>
            <ul class="divide-y divide-base-300">
              <li
                :for={item <- group.items}
                id={item_dom_id(item)}
                data-state={item_state(item)}
                class="grid gap-x-4 gap-y-2 py-3 first:pt-1 last:pb-0 sm:grid-cols-[9.5rem_minmax(0,1fr)_auto] sm:items-start"
              >
                <div id={"#{item_dom_id(item)}-state"} class="sm:pt-0.5">
                  <.status_badge kind={state_kind(item)} dot>
                    {state_label(item)}
                  </.status_badge>
                  <span :if={!item.answer} class="sr-only">
                    at this head
                  </span>
                </div>
                <div class={["min-w-0 space-y-1", item.answer && "text-muted"]}>
                  <p
                    :if={confirm_kind?(item.kind)}
                    id={"#{item_dom_id(item)}-explanation"}
                    class="break-words text-sm"
                  >
                    {explanation(item)}
                  </p>
                  <p
                    :if={!confirm_kind?(item.kind) && item.message != group.message}
                    class="break-words text-sm"
                  >
                    {item.message}
                  </p>
                  <.item_subject
                    item={item}
                    names={@subject_context.names}
                    files={@changed_files}
                  />
                  <p
                    :if={item.answer}
                    id={"#{item_dom_id(item)}-answer"}
                    class="font-mono text-xs text-muted"
                  >
                    {if item.answer.option, do: "Option #{item.answer.option} · "}by {email(
                      @emails,
                      item.answer.account_user_id
                    )} · {format_time(answered_at(item.answer))}
                    <span :if={item.answer.carried_from}>
                      · carried from {short_sha(item.answer.carried_from["head"])}
                    </span>
                    <span :if={item.answer.reapplied_from}>
                      · re-applied from {reapplied_by(@user_emails, item.answer.reapplied_from)}'s answer at {short_sha(
                        item.answer.reapplied_from["head"]
                      )}
                    </span>
                    <span :if={item.answer.note} class="block break-words font-sans text-sm italic">
                      “{item.answer.note}”
                    </span>
                  </p>
                  <.earlier_answer
                    :if={item.earlier_answer}
                    item={item}
                    emails={@emails}
                  />
                </div>
                <%= if !@project_archived? and may_answer?(item, @rights) do %>
                  <div class="-ml-2 flex flex-wrap items-center gap-1 sm:ml-0 sm:justify-end">
                    <.split_button
                      :if={approvable?(item)}
                      id={"#{item_dom_id(item)}-approve"}
                      phx-click="approve"
                      phx-value-item={item.id}
                      phx-value-head={@packet.head}
                      phx-disable-with={
                        if confirm_kind?(item.kind), do: "Confirming…", else: "Approving…"
                      }
                      aria-label={"#{answer_label(item, "approve")}: #{kind_label(item.kind)}"}
                      menu_label={
                        if confirm_kind?(item.kind),
                          do: "More ways to confirm: #{kind_label(item.kind)}",
                          else: "More ways to approve: #{kind_label(item.kind)}"
                      }
                    >
                      {answer_label(item, "approve")}
                      <:menu>
                        <button
                          id={"#{item_dom_id(item)}-approve-note"}
                          type="button"
                          class="menu-item"
                          phx-click={
                            "open_answer"
                            |> JS.push(value: %{item: item.id, answer: "approve"})
                            |> hide_popover("#{item_dom_id(item)}-approve-menu")
                          }
                        >
                          {if confirm_kind?(item.kind),
                            do: "Confirm with note…",
                            else: "Approve with note…"}
                        </button>
                      </:menu>
                    </.split_button>
                    <.button
                      :if={reapplicable?(item)}
                      id={"#{item_dom_id(item)}-reapply"}
                      type="button"
                      variant="outline"
                      size="sm"
                      phx-click="open_reapply"
                      phx-value-item={item.id}
                      aria-label={"#{reapply_label(item)}: #{kind_label(item.kind)}"}
                    >
                      {reapply_label(item)}…
                    </.button>
                    <.unapprove_button
                      :if={may_withdraw?(item, @rights)}
                      item={item}
                      head={@packet.head}
                    />
                    <.button
                      :for={answer <- other_answers(item) -- ["approve"]}
                      id={"#{item_dom_id(item)}-#{answer}"}
                      type="button"
                      variant="ghost"
                      size="sm"
                      phx-click="open_answer"
                      phx-value-item={item.id}
                      phx-value-answer={answer}
                      aria-label={"#{answer_label(item, answer)}: #{kind_label(item.kind)}"}
                    >
                      {answer_label(item, answer)}
                    </.button>
                  </div>
                <% else %>
                  <div :if={!@project_archived?} class="space-y-2 sm:max-w-56 sm:text-right">
                    <.unapprove_button
                      :if={may_withdraw?(item, @rights)}
                      item={item}
                      head={@packet.head}
                    />
                    <p id={"#{item_dom_id(item)}-who"} class="break-words text-xs text-muted">
                      {who_may_answer(item, @rights)}
                      <span :if={may_withdraw?(item, @rights)}>You can still withdraw this answer.</span>
                    </p>
                  </div>
                <% end %>
              </li>
            </ul>
          </section>
        </div>
        <div :if={@tasks != []} id="open-tasks" class="mt-6 space-y-2">
          <h3 class="font-mono text-xs font-semibold uppercase tracking-wide text-muted">
            Open tasks
          </h3>
          <ul class="space-y-2">
            <li :for={task <- @tasks} id={"task-#{task.id}"} class="text-sm">
              <span class="font-medium">{kind_label(task.kind)}</span>
              · {task_verb(task)} by {email(@emails, task.created_by_account_user_id)}
              <span :if={task.note} class="block break-words text-muted">“{task.note}”</span>
            </li>
          </ul>
        </div>
      </.panel>

      <.panel
        :if={@questions != []}
        id="questions-panel"
        title="Builder questions"
        icon="hero-chat-bubble-left-right"
      >
        <:actions>
          <span id="questions-answered" class="font-mono text-xs text-muted">
            {Enum.count(@questions, & &1.answered_at)} of {length(@questions)} answered
          </span>
        </:actions>
        <ul class="divide-y divide-base-300">
          <.builder_question
            :for={question <- Enum.sort_by(@questions, &(&1.answered_at != nil))}
            question={question}
            emails={@emails}
          />
        </ul>
      </.panel>

      <.panel
        id="evidence-panel"
        title={if @active?, do: "Evidence at head", else: "Last computed evidence"}
        icon="hero-beaker"
      >
        <p :if={!@active? and @loaded.verdict} id="evidence-frozen" class="mb-4 text-sm text-muted">
          From the verdict last computed before the change request was {@change_request.state}. Nothing updates it now.
        </p>
        <.list>
          <:item title="Required workflows">
            <span :if={workflows(@loaded.verdict) == []} class="text-muted">None required</span>
            <.workflow_evidence
              rows={workflows(@loaded.verdict)}
              id_prefix="workflow"
              run_to={&run_path(@current_account, @project, %{run_id: &1})}
            />
          </:item>
          <:item :if={resolution_workflows(@loaded.verdict) != []} title="On the merge resolution">
            <.workflow_evidence
              rows={resolution_workflows(@loaded.verdict)}
              id_prefix="resolution-workflow"
              run_to={&run_path(@current_account, @project, %{run_id: &1})}
            />
          </:item>
          <:item
            :for={{source, set} <- scenario_sets(@loaded.verdict)}
            title={"#{source} scenario set"}
          >
            <span id={"scenario-set-#{source}"}>
              Version {set["version"]} ·
              <.tag>{short_sha(set["digest"])}</.tag>
              <span :if={set_status(source, set)}>· {set_status(source, set)}</span>
            </span>
          </:item>
          <:item :if={!@active? and @loaded.verdict} title="Review count">
            <span id="evidence-review-count" class="font-mono">{cleared(@loaded.verdict)}</span>
          </:item>
          <:item title="Counted verification runs">
            <span :if={counted_runs(@loaded.verdict) == []} class="text-muted">None</span>
            <span class="inline-flex flex-wrap justify-end gap-1">
              <.tag :for={run <- counted_runs(@loaded.verdict)}>{run}</.tag>
            </span>
          </:item>
          <:item title="Claims">
            <span :if={@claims == nil} id="claims-summary" class="text-muted">
              No claims at this head
            </span>
            <span :if={@claims} id="claims-summary">
              {door_label(@claims["door"])} · {plural(
                @claims["safe_because"],
                "safe-because claim",
                "safe-because claims"
              )} · {plural(@claims["questions"], "question", "questions")} · {plural(
                @claims["left_open"],
                "open risk",
                "open risks"
              )}
            </span>
          </:item>
        </.list>
      </.panel>

      <.panel
        :if={@evidence}
        id="qa-panel"
        title="QA scenarios"
        icon="hero-clipboard-document-check"
        class="panel-wide-tables"
      >
        <p :if={!@active?} id="qa-frozen" class="mb-4 text-sm text-muted">
          From the verdict last computed before the change request was {@change_request.state}. Nothing updates it now.
        </p>
        <p :if={@evidence.sets == []} id="no-sets" class="text-sm text-muted">
          No scenario set has been uploaded.
        </p>
        <div class="space-y-8">
          <.qa_set
            :for={set <- @evidence.sets}
            set={set}
            emails={@emails}
            decide={
              if @active? and !@project_archived? and set.source == "intent",
                do: decide_state(@rights, set)
            }
            who={who_may_answer(set_item(), @rights)}
            form={@set_form}
            open={@open_scenarios}
            artifact_path={&artifact_path(@current_account, @project, &1, &2)}
          />
        </div>
        <div id="verify-runs-section" class="mt-8 space-y-3">
          <h3 class="font-mono text-xs font-semibold uppercase tracking-wide text-muted">
            Verification runs
          </h3>
          <.table
            id="verify-runs"
            rows={@evidence.runs}
            row_id={&"verify-run-#{&1.run_id}"}
            empty={@evidence.runs == []}
          >
            <:col :let={run} label="Run">
              <.tag>{short_sha(run.run_id)}</.tag>
            </:col>
            <:col :let={run} label="Set">
              <span class="whitespace-nowrap">{set_version_label(run)}</span>
            </:col>
            <:col :let={run} label="Commit">
              <.tag>{short_sha(run.commit)}</.tag>
            </:col>
            <:col :let={run} label="Finished">
              <span class="whitespace-nowrap font-mono text-xs">{format_time(run.finished_at)}</span>
            </:col>
            <:col :let={run} label="Results">
              <span class="whitespace-nowrap font-mono text-xs">{result_counts(run.counts)}</span>
            </:col>
            <:col :let={run} label="Grading">
              <span data-mark={run.mark}>
                <.status_badge kind={if run.mark == :counts, do: "primary", else: "neutral"}>
                  {run_mark_label(run.mark)}
                </.status_badge>
              </span>
            </:col>
            <:empty_state>
              <p id="no-verify-runs" class="p-4 text-sm text-muted">
                No verification run grades a set of this change request.
              </p>
            </:empty_state>
          </.table>
        </div>
      </.panel>

      <.panel
        :if={@evidence}
        id="workflow-runs-panel"
        title="Workflow runs at head"
        icon="hero-play-circle"
        class="change-panel-flush"
      >
        <:actions>
          <span
            :if={@loaded.verdict.head}
            id="workflow-runs-summary"
            class="block text-right font-normal normal-case tracking-normal text-muted"
          >
            {required_passed(@evidence.workflows)} · the run the verdict judged for each required workflow on {short_sha(
              @loaded.verdict.head
            )}
          </span>
        </:actions>
        <p
          :if={!@active?}
          id="workflow-runs-frozen"
          class="border-b border-[var(--line-soft)] px-4 py-3 text-sm text-muted"
        >
          The runs the last computed verdict saw on its head. Nothing updates them now.
        </p>
        <.table
          id="workflow-runs"
          rows={@evidence.workflows}
          row_id={&"workflow-run-#{&1.workflow}"}
          empty={@evidence.workflows == []}
          span_from={&if(&1.run, do: nil, else: 2)}
        >
          <:col :let={row} label="Workflow">
            <span class="flex flex-col items-end gap-0.5 md:items-start">
              <.link
                :if={row.run}
                id={"workflow-run-#{row.workflow}-link"}
                navigate={run_path(@current_account, @project, row.run)}
                class="ui-link"
                aria-label={"Run of #{row.workflow}"}
              >
                <.tag>{row.workflow}</.tag>
              </.link>
              <.tag :if={!row.run}>{row.workflow}</.tag>
              <span class="text-xs text-muted">
                {if row.required, do: "Required", else: "Not required"}
              </span>
            </span>
          </:col>
          <:col :let={row} label="Outcome">
            <.outcome_badge outcome={row.run && row.run.outcome} />
            <span
              :if={row.run && row.detail}
              id={"workflow-run-#{row.workflow}-uncounted"}
              class="mt-0.5 block text-xs text-muted"
            >
              Cannot count: {Rules.unqualified_message(row.detail)}
            </span>
          </:col>
          <:col :let={row} label="Started">
            <span :if={row.run} class="whitespace-nowrap font-mono text-xs">
              {format_time(row.run.started_at)}
            </span>
          </:col>
          <:col :let={row} label="Duration">
            <span :if={row.run} class="whitespace-nowrap font-mono text-xs">
              {duration(row.run.duration_ms)}
            </span>
          </:col>
          <:col :let={row} label="Trigger">
            <span :if={row.run} class="flex flex-col items-end gap-0.5 md:items-start">
              <span class="text-xs">{if row.run.ci, do: trigger(row.run.ci), else: "Local run"}</span>
              <.text_link
                :if={ci_url(row.run.ci)}
                id={"workflow-run-#{row.workflow}-ci"}
                href={ci_url(row.run.ci)}
              >
                <span class="text-xs">CI run</span>
              </.text_link>
              <span :if={row.run.ci && !ci_url(row.run.ci)} class="text-xs text-muted">
                No CI link
              </span>
            </span>
          </:col>
          <:span :let={row}>
            <span id={"workflow-run-#{row.workflow}-missing"} class="text-xs text-muted">
              {if row.detail,
                do: "No run that can count: " <> Rules.unqualified_message(row.detail),
                else: "No clean run of this workflow on the head"}
            </span>
          </:span>
          <:empty_state>
            <p id="no-workflow-runs" class="p-4 text-sm text-muted">
              {if @loaded.verdict.head,
                do: "No clean workflow run on this head.",
                else: "No head yet."}
            </p>
          </:empty_state>
        </.table>
      </.panel>

      <.panel
        id="code-reviews-panel"
        title="Code reviews"
        icon="hero-magnifying-glass"
        class="code-review-rows change-panel-flush"
      >
        <:actions>
          <span
            :if={@code_reviews != []}
            id="code-reviews-count"
            class="font-mono text-xs text-muted"
          >
            {plural_count(length(@code_reviews), "review", "reviews")}
          </span>
        </:actions>
        <.table
          id="code-reviews"
          rows={@streams.code_review_rows}
          row_item={fn {_id, row} -> row end}
          row_class={&review_row_class/1}
          span_from={&if(&1.details?, do: 0)}
          empty={@code_reviews == []}
        >
          <:col :let={%{review: review, open?: open?}} label="Outcome">
            <span class="inline-flex items-center gap-1 whitespace-nowrap">
              <.review_toggle review={review} open?={open?} />
              <span id={"code-review-#{review.review_id}-outcome"}>
                <.status_badge kind={review_outcome_kind(review)}>
                  {review_outcome(review)}
                </.status_badge>
              </span>
            </span>
          </:col>
          <:col :let={%{review: review}} label="Reviewed code">
            <span
              id={"code-review-#{review.review_id}-covers"}
              class="flex flex-col items-end gap-1 md:items-start"
            >
              <.tag>{short_sha(review.commit)}</.tag>
              <span class={["text-xs", !review.covers_head && "text-muted"]}>
                {review_coverage(review)}
              </span>
            </span>
          </:col>
          <:col :let={%{review: review}} label="Findings">
            <span
              id={"code-review-#{review.review_id}-counts"}
              class="flex flex-col items-end font-mono text-xs md:items-start"
            >
              <span
                :for={{count, one, many} <- review_counts(review)}
                class={["whitespace-nowrap", count == 0 && "text-muted"]}
              >
                {plural_count(count, one, many)}
              </span>
            </span>
          </:col>
          <:col :let={%{review: review}} label="Reviewer">
            <span
              id={"code-review-#{review.review_id}-reviewer"}
              class="flex min-w-0 flex-col items-end text-right text-xs wrap-anywhere md:items-start md:text-left"
            >
              <span class="text-sm">{review.reviewer_name}</span>
              <span :if={review.reviewer_model} class="font-mono">{review.reviewer_model}</span>
              <span class="text-muted">Self-reported</span>
            </span>
          </:col>
          <:col :let={%{review: review}} label="Stored">
            <span
              id={"code-review-#{review.review_id}-stored"}
              class="whitespace-nowrap font-mono text-xs"
            >
              {format_time(review.inserted_at)}
            </span>
          </:col>
          <:span :let={%{review: review, open?: open?}}>
            {open? &&
              live_render(@socket, CodeReview,
                id: "code-review-#{review.review_id}-content",
                session: %{
                  "account_slug" => @current_account.slug,
                  "project_slug" => @project.slug,
                  "number" => @number,
                  "review_id" => review.review_id
                }
              )}
          </:span>
          <:empty_state>
            <p id="no-code-reviews" class="p-4 text-sm text-muted">
              No code review has been posted to this change request.
            </p>
          </:empty_state>
        </.table>
      </.panel>

      <.panel id="details-panel" title="Details" icon="hero-document-text">
        <.list>
          <:item title="Head">
            <.tag :if={@change_request.head}>{short_sha(@change_request.head)}</.tag>
            <span :if={!@change_request.head} id="no-head" class="text-muted">No head yet</span>
          </:item>
          <:item title="Source branch">
            <.tag>{@change_request.source_branch}</.tag>
          </:item>
          <:item title="Target branch">
            <span id="target-branch"><.tag>{@change_request.target_branch}</.tag></span>
          </:item>
          <:item title="Opened by">{email(@emails, @change_request.opened_by_account_user_id)}</:item>
          <:item title="Change">
            <.text_link
              :if={@change_request.change_id && @change_stored?}
              id="change-id-link"
              navigate={change_path(@current_account, @project, @change_request.change_id)}
            >
              <span class="font-mono">{@change_request.change_id}</span>
            </.text_link>
            <span :if={@change_request.change_id && !@change_stored?} id="change-id-tag">
              <.tag>{@change_request.change_id}</.tag>
            </span>
            <span :if={!@change_request.change_id} class="text-muted">None</span>
          </:item>
          <:item title="Parent">
            <.text_link
              :if={@change_request.parent}
              id="parent-link"
              navigate={show_path(@current_account, @project, @change_request.parent.number)}
            >
              #{@change_request.parent.number} {@change_request.parent.title}
            </.text_link>
            <span :if={!@change_request.parent} class="text-muted">None</span>
          </:item>
          <:item title="Opened">
            <span class="font-mono">{format_time(@change_request.inserted_at)}</span>
          </:item>
        </.list>
      </.panel>

      <.panel id="merge-panel" title="Merge" icon="hero-arrow-down-on-square">
        <%= cond do %>
          <% @change_request.state == "merged" -> %>
            <.list>
              <:item title="Merged commit">
                <.tag>{short_sha(@change_request.merged_commit)}</.tag>
              </:item>
              <:item title="Into">
                <.tag>{@change_request.merged_target_branch}</.tag>
              </:item>
              <:item title="Merged at">
                <span class="font-mono">{format_time(@change_request.merged_at)}</span>
              </:item>
              <:item title="Verdict at merge">
                <.verdict_badge state={@change_request.merged_verdict_state} />
              </:item>
              <:item title="Lease">
                <span :if={@change_request.merged_without_lease} id="merged-without-lease">
                  Merged without a lease
                </span>
                <span :if={!@change_request.merged_without_lease}>Merged under a lease</span>
              </:item>
            </.list>
          <% @lease -> %>
            <p id="lease-held" class="text-sm">
              Key
              <.tag>{@lease.api_key && @lease.api_key.name}</.tag>
              holds the merge lease on
              <.tag>{@lease.target_branch}</.tag>
              until <span class="font-mono">{format_time(@lease.expires_at)}</span>.
            </p>
          <% @active? -> %>
            <p id="no-lease" class="text-sm text-muted">No lease held</p>
          <% true -> %>
            <p class="text-sm text-muted">Closed without a merge.</p>
        <% end %>
        <div
          :if={@merge_approval}
          id="merge-approval"
          class="mt-4 space-y-2 border-t border-base-300 pt-4"
        >
          <p class="break-words text-sm">
            Merge approved by the orchestrator, {email(@emails, @merge_approval.account_user_id)}
            <span class="whitespace-nowrap font-mono text-xs text-muted">
              · {format_time(@merge_approval.approved_at)}
            </span>
          </p>
          <p
            :if={@active? and match?({:lapsed, _}, @merge_standing)}
            id="merge-approval-lapsed"
            class="break-words text-sm text-warning"
            role="note"
          >
            {lapsed_approval(@merge_standing, email(@emails, @merge_approval.account_user_id))}
          </p>
          <.submitted_text
            :if={@merge_approval.note}
            id="merge-approval-note"
            label="Note"
            text={@merge_approval.note}
          />
        </div>
      </.panel>

      <.panel id="history-panel" title="History" icon="hero-clock">
        <ol class="space-y-2">
          <li id="history-opened" class="text-sm">
            Opened as draft by {email(@emails, @change_request.opened_by_account_user_id)}
            <span class="whitespace-nowrap font-mono text-xs text-muted">
              · {format_time(@change_request.inserted_at)}
            </span>
          </li>
          <li :for={event <- @loaded.history} id={"history-#{event.id}"} class="text-sm">
            <.state_badge state={event.from_state} />
            <span aria-hidden="true">→</span>
            <span class="sr-only">to</span>
            <.state_badge state={event.to_state} /> by {email(@emails, event.account_user_id)}
            <span class="whitespace-nowrap font-mono text-xs text-muted">
              · {format_time(event.inserted_at)}
            </span>
          </li>
        </ol>
      </.panel>
    </div>

    <.evidence_lightbox
      :if={@lightbox}
      box={@lightbox}
      artifact_path={&artifact_path(@current_account, @project, &1, &2)}
    />

    <.editor_dialog
      :if={@dialog}
      id="answer-dialog"
      title={dialog_title(@dialog.item, @dialog.answer)}
      on_cancel="cancel_answer"
    >
      <.form for={@answer_form} id="answer-form" phx-submit="submit_answer">
        <p class="mb-4 break-words text-sm">
          {cond do
            @dialog.item.kind == "question" -> @dialog.item.data[:text]
            confirm_kind?(@dialog.item.kind) -> explanation(@dialog.item)
            true -> @dialog.item.message
          end}
        </p>
        <.input
          :if={@dialog.answer == "choose"}
          field={@answer_form[:option]}
          type="select"
          label="Option"
          options={@dialog.options}
        />
        <.input
          field={@answer_form[:note]}
          type="textarea"
          label={if note_required?(@dialog.answer), do: "Note", else: "Note (optional)"}
          maxlength="10000"
        />
        <p class="mt-2 font-mono text-xs text-muted">
          Answers head {short_sha(@dialog.head) || "none"}
        </p>
        <.dialog_actions>
          <.button type="button" variant="ghost" phx-click="cancel_answer">Cancel</.button>
          <.button
            id="answer-confirm"
            type="submit"
            variant="primary"
            phx-disable-with="Saving…"
          >
            {answer_label(@dialog.item, @dialog.answer)}
          </.button>
        </.dialog_actions>
      </.form>
    </.editor_dialog>

    <.editor_dialog
      :if={@bulk}
      id="bulk-dialog"
      title={"Approve #{ReasonText.count_label(@bulk.kind, length(@bulk.items))}"}
      on_cancel="cancel_bulk"
    >
      <.form for={@bulk_form} id="bulk-form" phx-submit="submit_bulk">
        <p class="mb-2 text-sm">
          This approves each of these items at this head. Items already answered keep their answer.
        </p>
        <ul
          id="bulk-items"
          class="mb-4 max-h-64 space-y-1 overflow-y-auto rounded border border-base-300 p-2"
        >
          <li :for={item <- @bulk.items} class="break-all font-mono text-xs">
            {bulk_line(item)}
          </li>
        </ul>
        <.input
          field={@bulk_form[:note]}
          type="textarea"
          label="Note (optional)"
          maxlength="10000"
        />
        <p class="mt-2 font-mono text-xs text-muted">
          Answers head {short_sha(@bulk.head) || "none"}
        </p>
        <.dialog_actions>
          <.button type="button" variant="ghost" phx-click="cancel_bulk">Cancel</.button>
          <.button id="bulk-confirm" type="submit" variant="primary" phx-disable-with="Saving…">
            Approve {length(@bulk.items)}
          </.button>
        </.dialog_actions>
      </.form>
    </.editor_dialog>

    <.editor_dialog
      :if={@reapply}
      id="reapply-dialog"
      title={"Re-apply #{plural_count(length(@reapply.items), "earlier answer", "earlier answers")}"}
      on_cancel="cancel_reapply"
    >
      <.form for={to_form(%{}, as: :reapply)} id="reapply-form" phx-submit="submit_reapply">
        <p class="mb-2 text-sm">
          You answer each of these items at this head with the earlier answer shown, as yourself. Check each one before you confirm.
        </p>
        <ul
          id="reapply-items"
          class="mb-4 max-h-64 space-y-2 overflow-y-auto rounded border border-base-300 p-2"
        >
          <li :for={item <- @reapply.items} class="space-y-0.5 text-sm">
            <span class="font-medium">{kind_label(item.kind)}</span>
            <span class="block break-all font-mono text-xs">{reapply_subject(item)}</span>
            <span class="block font-mono text-xs text-muted">
              {earlier_line(item, @emails)}
            </span>
            <span
              :if={item.earlier_answer.answer.note}
              class="block break-words text-xs italic text-muted"
            >
              “{item.earlier_answer.answer.note}”
            </span>
          </li>
        </ul>
        <p class="mt-2 font-mono text-xs text-muted">
          Answers head {short_sha(@reapply.head) || "none"}
        </p>
        <.dialog_actions>
          <.button type="button" variant="ghost" phx-click="cancel_reapply">Cancel</.button>
          <.button
            id="reapply-confirm"
            type="submit"
            variant="primary"
            phx-disable-with="Saving…"
          >
            Re-apply {length(@reapply.items)}
          </.button>
        </.dialog_actions>
      </.form>
    </.editor_dialog>
    """
  end

  @impl true
  def handle_event("open_bulk", %{"kind" => kind}, socket) do
    %{packet: packet, rights: rights} = socket.assigns
    group = Enum.find(item_groups(packet), &(&1.kind == kind))
    items = if group, do: bulk_items(group, rights), else: []

    if items != [] do
      {:noreply,
       assign(socket,
         bulk: %{kind: kind, head: packet.head, items: items},
         bulk_form: to_form(%{"note" => ""}, as: :bulk)
       )}
    else
      {:noreply, socket}
    end
  end

  def handle_event("cancel_bulk", _params, socket), do: {:noreply, close_bulk(socket)}

  def handle_event("open_reapply", params, socket) do
    %{packet: packet, rights: rights} = socket.assigns

    items =
      case params do
        %{"item" => item_id} ->
          packet
          |> reapplicable_items(rights)
          |> Enum.filter(&(&1.id == item_id))

        _bulk ->
          bulk_reapply_items(packet, rights)
      end

    if items == [],
      do: {:noreply, socket},
      else: {:noreply, assign(socket, reapply: %{head: packet.head, items: items})}
  end

  def handle_event("cancel_reapply", _params, socket),
    do: {:noreply, assign(socket, reapply: nil)}

  def handle_event("submit_reapply", _params, %{assigns: %{reapply: nil}} = socket),
    do: {:noreply, socket}

  def handle_event("submit_reapply", _params, socket) do
    %{reapply: reapply, current_scope: scope, current_account: account} = socket.assigns
    socket = assign(socket, reapply: nil)

    case Accounts.get_account_user(scope.user, account) do
      nil ->
        {:noreply, put_flash(socket, :error, "You can't answer this item")}

      membership ->
        socket.assigns.change_request
        |> Review.reapply(Review.dashboard_actor(membership), %{
          "head" => reapply.head,
          "item_ids" => Enum.map(reapply.items, & &1.id)
        })
        |> reapplied(reapply.items, socket)
    end
  end

  def handle_event("submit_bulk", _params, %{assigns: %{bulk: nil}} = socket),
    do: {:noreply, socket}

  def handle_event("submit_bulk", %{"bulk" => params}, socket) do
    %{bulk: bulk, current_scope: scope, current_account: account} = socket.assigns
    note = if params["note"] in [nil, ""], do: nil, else: params["note"]

    case Accounts.get_account_user(scope.user, account) do
      nil ->
        {:noreply, socket |> close_bulk() |> put_flash(:error, "You can't answer this item")}

      membership ->
        socket.assigns.change_request
        |> Review.approve_all(
          Review.dashboard_actor(membership),
          bulk.head,
          Enum.map(bulk.items, & &1.id),
          note
        )
        |> bulk_approved(params, socket)
    end
  end

  def handle_event("decide_set", %{"digest" => digest, "answer" => answer} = params, socket)
      when answer in ~w(approve reject) do
    %{evidence: evidence, current_scope: scope, current_account: account} = socket.assigns
    set = evidence && Enum.find(evidence.sets, &(&1.source == "intent"))
    note = get_in(params, ["set_decision", "note"]) || ""

    with true <- set != nil and decide_state(socket.assigns.rights, set) == :may,
         membership when membership != nil <- Accounts.get_account_user(scope.user, account) do
      body =
        if answer == "reject",
          do: %{"digest" => digest, "note" => note},
          else: %{"digest" => digest}

      socket.assigns.change_request
      |> ScenarioSets.decide(membership, nil, String.to_existing_atom(answer), body)
      |> set_decided(answer, note, socket)
    else
      _refused -> {:noreply, socket}
    end
  end

  def handle_event("open_answer", %{"item" => item_id, "answer" => answer}, socket) do
    %{packet: packet, rights: rights} = socket.assigns
    item = packet && Enum.find(packet.items, &(&1.id == item_id))

    if item && answer in item.answers && may_answer?(item, rights) do
      options = (answer == "choose" && (item.data[:options] || [])) || []
      params = %{"note" => "", "option" => List.first(options)}

      {:noreply,
       assign(socket,
         dialog: %{item: item, answer: answer, head: packet.head, options: options},
         answer_form: to_form(params, as: :answer)
       )}
    else
      {:noreply, socket}
    end
  end

  def handle_event(event, %{"item" => item_id} = params, socket)
      when event in ~w(approve unapprove) do
    %{packet: packet, rights: rights} = socket.assigns
    %{current_scope: scope, current_account: account} = socket.assigns
    item = packet && Enum.find(packet.items, &(&1.id == item_id))
    membership = Accounts.get_account_user(scope.user, account)
    rights = %{rights | membership: membership}

    refusal =
      item &&
        if(event == "approve",
          do: answer_refusal(item, rights),
          else: withdraw_refusal(item, rights)
        )

    head = params["head"]

    cond do
      item == nil ->
        {:noreply, socket |> put_flash(:error, error_message(:not_found)) |> reload()}

      refusal != nil ->
        {:noreply, put_flash(socket, :error, error_message(refusal))}

      event == "approve" ->
        socket.assigns.change_request
        |> Review.answer(Review.dashboard_actor(membership), item_id, %{
          "head" => head,
          "answer" => "approve"
        })
        |> one_click(socket)

      true ->
        socket.assigns.change_request
        |> Review.withdraw(Review.dashboard_actor(membership), item_id, head)
        |> one_click(socket)
    end
  end

  def handle_event("toggle_changed_files", _params, socket) do
    socket = assign(socket, changed_files_open?: !socket.assigns.changed_files_open?)

    {:noreply,
     assign(socket,
       changed_files:
         changed_files(
           socket.assigns.changed_files_open?,
           socket.assigns.change_request,
           socket.assigns.packet
         )
     )}
  end

  def handle_event("toggle_scenario", %{"source" => source, "id" => id}, socket) do
    key = {source, id}
    open = socket.assigns.open_scenarios

    open =
      cond do
        MapSet.member?(open, key) -> MapSet.delete(open, key)
        scenario_row?(socket.assigns.evidence, source, id) -> MapSet.put(open, key)
        true -> open
      end

    {:noreply, assign(socket, open_scenarios: open)}
  end

  def handle_event("toggle_code_review", %{"id" => id}, socket) do
    {:noreply, set_review_open(socket, id, socket.assigns.open_reviews[id] != true)}
  end

  def handle_event("open_code_review", %{"id" => id}, socket),
    do: {:noreply, set_review_open(socket, id, true)}

  def handle_event(
        "open_evidence",
        %{"source" => source, "id" => id, "artifact" => artifact_id},
        socket
      ) do
    with {run_id, items} <- scenario_previews(socket.assigns.evidence, source, id),
         index when is_integer(index) <- Enum.find_index(items, &(&1.id == artifact_id)) do
      {:noreply, show_evidence(socket, %{run_id: run_id, items: items, index: index})}
    else
      _not_previewable -> {:noreply, socket}
    end
  end

  def handle_event("step_evidence", %{"by" => by}, socket),
    do: {:noreply, step_lightbox(socket, String.to_integer(by))}

  def handle_event("evidence_key", %{"key" => "ArrowLeft"}, socket),
    do: {:noreply, step_by_key(socket, -1)}

  def handle_event("evidence_key", %{"key" => "ArrowRight"}, socket),
    do: {:noreply, step_by_key(socket, 1)}

  def handle_event("evidence_key", _params, socket), do: {:noreply, socket}

  def handle_event("close_evidence", _params, socket),
    do: {:noreply, assign(socket, lightbox: nil)}

  def handle_event("cancel_answer", _params, socket),
    do: {:noreply, close_dialog(socket)}

  def handle_event("submit_answer", _params, %{assigns: %{dialog: nil}} = socket),
    do: {:noreply, socket}

  def handle_event("submit_answer", %{"answer" => params}, socket) do
    %{dialog: dialog, current_scope: scope, current_account: account} = socket.assigns

    case Accounts.get_account_user(scope.user, account) do
      nil ->
        {:noreply, socket |> close_dialog() |> put_flash(:error, "You can't answer this item")}

      membership ->
        body = answer_body(dialog, params)

        socket.assigns.change_request
        |> Review.answer(Review.dashboard_actor(membership), dialog.item.id, body)
        |> answered(params, socket)
    end
  end

  defp answer_body(dialog, params) do
    note = params["note"]

    %{"head" => dialog.head, "answer" => dialog.answer}
    |> then(&if(note in [nil, ""], do: &1, else: Map.put(&1, "note", note)))
    |> then(&if(dialog.answer == "choose", do: Map.put(&1, "option", params["option"]), else: &1))
  end

  defp one_click({:ok, _answer}, socket), do: {:noreply, reload(socket)}

  defp one_click({:error, reason}, socket),
    do: {:noreply, socket |> put_flash(:error, error_message(reason)) |> reload()}

  defp answered({:ok, _answer}, _params, socket) do
    {:noreply, socket |> close_dialog() |> put_flash(:info, "Answer recorded.") |> reload()}
  end

  defp answered({:error, {:invalid_body, errors}}, params, socket) do
    field_errors =
      for {field, messages} <- errors,
          field in ~w(note option),
          message <- messages,
          do:
            {String.to_existing_atom(field),
             {field_message(message, socket.assigns.dialog.item), []}}

    if field_errors == [] do
      {:noreply,
       socket
       |> close_dialog()
       |> put_flash(:error, "This answer isn't allowed for the item.")
       |> reload()}
    else
      {:noreply,
       assign(socket,
         answer_form: to_form(params, as: :answer, errors: field_errors, action: :validate)
       )}
    end
  end

  defp answered({:error, reason}, _params, socket) do
    {:noreply, socket |> close_dialog() |> put_flash(:error, error_message(reason)) |> reload()}
  end

  defp set_decided({:ok, _status, _decision}, answer, _note, socket) do
    message = if answer == "approve", do: "Intent set approved.", else: "Intent set rejected."

    {:noreply,
     socket
     |> assign(set_form: set_form())
     |> hide_set_popover()
     |> put_flash(:info, message)
     |> reload()}
  end

  defp set_decided({:error, {:invalid_body, _errors}}, _answer, note, socket) do
    error = {:note, {"Write a note so the author knows what to change.", []}}

    {:noreply,
     assign(socket,
       set_form: to_form(%{"note" => note}, as: :set_decision, errors: [error], action: :validate)
     )}
  end

  defp set_decided({:error, reason}, _answer, _note, socket) do
    {:noreply,
     socket |> hide_set_popover() |> put_flash(:error, error_message(reason)) |> reload()}
  end

  defp set_form, do: to_form(%{"note" => ""}, as: :set_decision)

  defp hide_set_popover(socket),
    do: push_event(socket, "gf:popover", %{id: "qa-set-intent-decide", action: "hide"})

  defp decide_state(rights, %{set: data}) do
    cond do
      not Map.has_key?(data, "approved") -> nil
      data["approved"] -> nil
      may_answer?(set_item(), rights) -> :may
      true -> :may_not
    end
  end

  defp scenario_counts(rows) do
    rows
    |> Enum.frequencies_by(& &1["priority"])
    |> Enum.sort_by(fn {priority, _n} -> priority != "must" end)
    |> Enum.map_join(", ", fn {priority, n} ->
      "#{n} #{priority} scenario#{if n != 1, do: "s"}"
    end)
  end

  defp field_message("is required for " <> answer, item),
    do:
      "Write a note. #{answer_label(item, answer)} needs one so the author knows what to change."

  defp field_message(message, _item), do: message

  defp error_message({:stale_head, _head}),
    do: "A new head was reported. Review the items at the new head."

  defp error_message(:answered),
    do: "Some of these items were answered meanwhile. Nothing was approved; review them again."

  defp error_message(:not_found), do: "This item no longer needs an answer at this head."

  defp error_message(:not_approved),
    do: "This item's answer changed meanwhile. Nothing was withdrawn; review it again."

  defp error_message({:orchestrator_forbidden, reason}), do: Orchestrator.refusal(reason) <> "."
  defp error_message(:forbidden), do: "You can't answer this item"
  defp error_message(:not_active), do: "This change request is no longer open"
  defp error_message(:stale_digest), do: "The scenario set changed. Review the items again."

  defp scenario_row?(nil, _source, _id), do: false

  defp scenario_row?(evidence, source, id),
    do:
      Enum.any?(
        evidence.sets,
        &(&1.source == source and Enum.any?(&1.rows, fn r -> r["id"] == id end))
      )

  # The evidence the lightbox steps through, in the order the row shows it.
  defp scenario_previews(nil, _source, _id), do: nil

  defp scenario_previews(evidence, source, id) do
    with %{} = set <- Enum.find(evidence.sets, &(&1.source == source)),
         %{"run_id" => run_id} when is_binary(run_id) <- Enum.find(set.rows, &(&1["id"] == id)),
         %{evidence: artifacts} <- get_in(set.details, [run_id, id]) do
      {images, files} = Enum.split_with(artifacts, &image?/1)
      {run_id, images ++ Enum.filter(files, &EvidencePreview.kind/1)}
    else
      _no_result -> nil
    end
  end

  defp image?(artifact), do: EvidencePreview.kind(artifact) == :image

  defp show_evidence(socket, box) do
    artifact = Enum.at(box.items, box.index)
    project = socket.assigns.project
    socket = assign(socket, lightbox: Map.put(box, :text, :loading))

    if EvidencePreview.kind(artifact) == :text do
      start_async(socket, :evidence_text, fn ->
        {artifact.id, EvidencePreview.text(project, box.run_id, artifact)}
      end)
    else
      socket
    end
  end

  # In a video the arrow keys seek, so they do not step there.
  defp step_by_key(%{assigns: %{lightbox: box}} = socket, by) do
    if box && EvidencePreview.kind(Enum.at(box.items, box.index)) == :video,
      do: socket,
      else: step_lightbox(socket, by)
  end

  defp step_lightbox(%{assigns: %{lightbox: nil}} = socket, _by), do: socket

  defp step_lightbox(%{assigns: %{lightbox: box}} = socket, by) do
    case Integer.mod(box.index + by, length(box.items)) do
      index when index == box.index -> socket
      index -> show_evidence(socket, %{box | index: index})
    end
  end

  defp close_dialog(socket), do: assign(socket, dialog: nil, answer_form: nil)
  defp close_bulk(socket), do: assign(socket, bulk: nil, bulk_form: nil)

  defp reapplied({:ok, answers}, _items, socket) do
    message = "#{plural_count(length(answers), "earlier answer", "earlier answers")} re-applied."
    {:noreply, socket |> put_flash(:info, message) |> reload()}
  end

  # Names the listed items whose `item_ids[<index>]` the re-apply refused.
  defp reapplied({:error, {:invalid_body, errors}}, items, socket) do
    refused =
      for {item, index} <- Enum.with_index(items),
          Map.has_key?(errors, "item_ids[#{index}]"),
          do: "#{kind_label(item.kind)} · #{reapply_subject(item)}"

    subject =
      case refused do
        [] -> "an item was"
        [one] -> "#{one} was"
        many -> "#{Enum.join(many, "; ")} were"
      end

    message =
      "Nothing was re-applied: #{subject} answered or changed meanwhile and can no longer be re-applied at this head. Review the items again."

    {:noreply, socket |> put_flash(:error, message) |> reload()}
  end

  defp reapplied({:error, :not_active}, _items, socket) do
    message =
      "This change request is no longer open, so nothing was re-applied. Its items can be answered again only once it is reopened."

    {:noreply, socket |> put_flash(:error, message) |> reload()}
  end

  defp reapplied({:error, reason}, _items, socket),
    do: {:noreply, socket |> put_flash(:error, error_message(reason)) |> reload()}

  defp bulk_approved({:ok, answers}, _params, socket) do
    {:noreply,
     socket
     |> close_bulk()
     |> put_flash(:info, "#{length(answers)} items approved.")
     |> reload()}
  end

  defp bulk_approved({:error, {:invalid_body, _errors}}, params, socket) do
    error = {:note, {"must be at most 10,000 bytes", []}}

    {:noreply,
     assign(socket,
       bulk_form: to_form(params, as: :bulk, errors: [error], action: :validate)
     )}
  end

  defp bulk_approved({:error, :not_found}, params, socket),
    do:
      bulk_approved(
        {:error,
         "Some of these items no longer need an answer at this head. Nothing was approved."},
        params,
        socket
      )

  defp bulk_approved({:error, message}, _params, socket) when is_binary(message),
    do: {:noreply, socket |> close_bulk() |> put_flash(:error, message) |> reload()}

  defp bulk_approved({:error, reason}, _params, socket) do
    {:noreply, socket |> close_bulk() |> put_flash(:error, error_message(reason)) |> reload()}
  end

  @impl true
  def handle_async(:evidence_text, _result, %{assigns: %{lightbox: nil}} = socket),
    do: {:noreply, socket}

  def handle_async(:evidence_text, result, %{assigns: %{lightbox: box}} = socket) do
    shown = Enum.at(box.items, box.index).id

    case result do
      {:ok, {^shown, text}} -> {:noreply, assign(socket, lightbox: %{box | text: text})}
      {:ok, {_left, _text}} -> {:noreply, socket}
      {:exit, _reason} -> {:noreply, assign(socket, lightbox: %{box | text: {:error, :exit}})}
    end
  end

  @impl true
  def handle_info({:project_event, _project_id}, %{assigns: %{refresh_scheduled: true}} = socket),
    do: {:noreply, socket}

  def handle_info({:project_event, _project_id}, socket) do
    Process.send_after(self(), :refresh, @refresh_ms)
    {:noreply, assign(socket, refresh_scheduled: true)}
  end

  def handle_info(:refresh, socket),
    do: {:noreply, socket |> assign(refresh_scheduled: false) |> reload()}

  # Membership is checked on every reload: removing a member does not close
  # the pages they have open.
  defp reload(socket) do
    %{current_scope: scope, current_account: account} = socket.assigns

    with {:member, %{}} <- {:member, Accounts.get_account_user(scope.user, account)},
         {:ok, change_request} <-
           ChangeRequests.get_with_verdict(socket.assigns.project, socket.assigns.number) do
      load(socket, change_request)
    else
      {:member, nil} ->
        socket
        |> put_flash(
          :error,
          "You are no longer a member of #{account.name}. Pick an account you belong to."
        )
        |> redirect(to: ~p"/dashboard")

      {:error, :not_found} ->
        socket
    end
  end

  defp shown_verdict(%{state: "merged"} = cr, _verdict),
    do: %{
      state: cr.merged_verdict_state,
      head: cr.merged_head,
      reasons: cr.merged_reasons || [],
      policy_version: cr.merged_policy_version,
      computed_at: nil
    }

  defp shown_verdict(%{state: "closed"}, _verdict), do: nil
  defp shown_verdict(_cr, nil), do: nil

  defp shown_verdict(_cr, verdict),
    do: %{
      state: verdict.state,
      head: verdict.head,
      reasons: verdict.reasons,
      policy_version: verdict.policy_version,
      computed_at: verdict.computed_at
    }

  # On a draft or open change request whose stored verdict is blocked by
  # reviewers' requests for changes: their count, and the packet items
  # with a current request_change or reject answer, which stay listed
  # after their tasks are done.
  defp requested_changes(%{active?: true, shown: %{state: "blocked"}} = assigns) do
    count = (assigns.loaded.verdict.review || %{})["requested_changes"] || 0

    items =
      for item <- (assigns.packet && assigns.packet.items) || [],
          item.kind != "scenario_set_approval",
          item_state(item) == "changes",
          do: item

    if count > 0, do: %{count: count, items: items}
  end

  defp requested_changes(_assigns), do: nil

  # A carried answer shows when a person gave the original answer.
  defp answered_at(%{carried_from: %{"answered_at" => at}}) do
    {:ok, datetime, _offset} = DateTime.from_iso8601(at)
    datetime
  end

  defp answered_at(answer), do: answer.inserted_at

  defp may_answer?(item, rights), do: answer_refusal(item, rights) == nil

  # Why the member may not answer the item, or nil. The approver rule comes
  # before the orchestrator's limit, as in the domain.
  defp answer_refusal(_item, %{membership: nil}), do: :forbidden

  defp answer_refusal(%{kind: kind}, %{may_approve?: false}) when kind in @approval_kinds,
    do: :forbidden

  defp answer_refusal(item, %{orchestrator: orchestrator}) do
    case Orchestrator.allow(orchestrator, {:answer_reviews, Items.risk(item)}) do
      :ok -> nil
      {:error, refusal} -> refusal
    end
  end

  defp may_withdraw?(item, rights),
    do: withdrawable?(item) and withdraw_refusal(item, rights) == nil

  # A withdrawal stores no answer, so the orchestrator's limit does not
  # apply to it, here or in `Review.withdraw/4`.
  defp withdraw_refusal(item, rights), do: answer_refusal(item, %{rights | orchestrator: nil})

  # A decision on the intent set follows the rules of its review item.
  defp set_item, do: %{kind: "scenario_set_approval", subject: []}

  defp who_may_answer(item, rights) do
    case {answer_refusal(item, rights), rights} do
      {{:orchestrator_forbidden, :admin}, _rights} ->
        "The project's orchestrator limit refuses this: orchestrator.user_id names you, and an owner or admin cannot act as the orchestrator. Another member can decide."

      {{:orchestrator_forbidden, {setting, value}}, _rights} ->
        "The project's orchestrator limit refuses this: orchestrator.#{setting} is #{value}. Another member can decide."

      {_forbidden, %{approver: "other_member"}} ->
        "Another member must approve this set"

      {_forbidden, %{approver: "admin"}} ->
        "An owner or admin must approve this set"

      _not_a_member ->
        "Only account members can answer this item"
    end
  end

  defp cleared(%{review: %{"items" => items, "cleared" => cleared}}),
    do: "#{cleared} of #{items} cleared"

  defp cleared(_verdict), do: "0 of 0 cleared"

  # Each required workflow with its status (`Packet.workflows/1`) and the
  # run and detail its assessment was judged on.
  defp workflows(nil), do: []

  defp workflows(verdict) do
    evidence = verdict.inputs["workflow_evidence"] || %{}

    for {name, status} <- Packet.workflows(verdict),
        do: workflow_row(name, status, evidence[name])
  end

  defp resolution_workflows(%{inputs: %{"resolution_workflow_evidence" => evidence}})
       when is_map(evidence) do
    for {name, assessment} <- Enum.sort(evidence) do
      status =
        case assessment do
          %{"state" => "qualified"} -> "passed"
          %{"state" => state} -> state
          nil -> "missing"
        end

      workflow_row(name, status, assessment)
    end
  end

  defp resolution_workflows(_verdict), do: []

  defp workflow_row(name, status, assessment) do
    assessment = assessment || %{}
    %{name: name, status: status, run_id: assessment["run_id"], detail: assessment["detail"]}
  end

  attr :rows, :list, required: true
  attr :id_prefix, :string, required: true
  attr :run_to, :any, required: true

  defp workflow_evidence(assigns) do
    ~H"""
    <span class="flex flex-col items-end gap-2">
      <span
        :for={row <- @rows}
        id={"#{@id_prefix}-#{row.name}"}
        data-state={row.status}
        class="flex flex-col items-end gap-0.5"
      >
        <span class="inline-flex items-center gap-1">
          <.tag>{row.name}</.tag>
          <.status_badge kind={workflow_kind(row.status)} dot={row.status == "unqualified"}>
            {workflow_label(row.status)}
          </.status_badge>
        </span>
        <span :if={row.detail} id={"#{@id_prefix}-#{row.name}-detail"} class="text-xs text-muted">
          {unqualified_text(row.detail)}
        </span>
        <.text_link
          :if={row.run_id}
          id={"#{@id_prefix}-#{row.name}-run"}
          navigate={@run_to.(row.run_id)}
          aria-label={"Judged run of #{row.name}"}
        >
          <span class="text-xs">Judged run {String.slice(row.run_id, 0, 8)}</span>
        </.text_link>
      </span>
    </span>
    """
  end

  defp workflow_kind("passed"), do: "primary"
  defp workflow_kind("failed"), do: "error"
  defp workflow_kind(_status), do: "neutral"

  defp workflow_label("passed"), do: "Passed"
  defp workflow_label("failed"), do: "Failed"
  defp workflow_label("missing"), do: "Missing"
  defp workflow_label("unqualified"), do: "Unqualified"
  defp workflow_label(status), do: status

  defp unqualified_text(detail) do
    message = Rules.unqualified_message(detail)
    String.upcase(String.first(message)) <> String.slice(message, 1..-1//1) <> "."
  end

  defp scenario_sets(nil), do: []

  defp scenario_sets(verdict) do
    for source <- ~w(intent diff),
        set = (verdict.scenarios || %{})[source],
        set != nil,
        do: {source, set}
  end

  defp set_status("intent", %{"approved" => approved}),
    do: if(approved, do: "approved", else: "not approved")

  defp set_status("intent", _set), do: nil

  defp set_status("diff", set), do: if(set["accepted"], do: "accepted", else: "not accepted")

  defp counted_runs(nil), do: []
  defp counted_runs(verdict), do: verdict.counted_runs || []

  attr :review, :map, required: true
  attr :open?, :boolean, required: true

  defp review_toggle(assigns) do
    assigns = assign(assigns, id: "code-review-#{assigns.review.review_id}")

    ~H"""
    <.button
      id={"#{@id}-toggle"}
      type="button"
      variant="ghost"
      size="sm"
      icon={if @open?, do: "hero-chevron-down", else: "hero-chevron-right"}
      phx-click="toggle_code_review"
      phx-value-id={@review.review_id}
      aria-expanded={to_string(@open?)}
      aria-controls={@open? && "#{@id}-details"}
    >
      <span class="sr-only">
        {if @open?, do: "Hide", else: "Show"} the {review_outcome(@review)} review by {@review.reviewer_name}, stored {format_time(
          @review.inserted_at
        )}
      </span>
    </.button>
    """
  end

  defp review_outcome(review), do: Map.fetch!(@review_outcomes, review.outcome)

  defp review_outcome_kind(%{covers_head: true, outcome: "ship"}), do: "primary"
  defp review_outcome_kind(%{covers_head: true, outcome: "dont_ship"}), do: "error"
  defp review_outcome_kind(_review), do: "neutral"

  defp review_coverage(%{covers_head: true}), do: "Covers the current head"
  defp review_coverage(%{dirty: true}), do: "Read uncommitted code"
  defp review_coverage(_review), do: "Covers another commit only"

  defp review_counts(review),
    do: review_counts(review.blocker_count, review.should_fix_count, review.note_count)

  defp review_counts(blockers, should_fix, notes) do
    [
      {blockers, "blocker", "blockers"},
      {should_fix, "should fix", "should fix"},
      {notes, "note", "notes"}
    ]
  end

  attr :set, :map, required: true
  attr :emails, :map, required: true
  attr :decide, :atom, default: nil, doc: "`:may`, `:may_not` or nil (no control)"
  attr :who, :string, default: nil
  attr :form, :any, default: nil
  attr :open, MapSet, required: true
  attr :artifact_path, :any, required: true, doc: "the function of run ID and artifact ID"

  defp qa_set(assigns) do
    assigns =
      assign(assigns,
        source: assigns.set.source,
        data: assigns.set.set,
        version: assigns.set.version
      )

    ~H"""
    <section id={"qa-set-#{@source}"} class="space-y-4">
      <div class="flex flex-wrap items-center gap-2">
        <h3 class="text-sm font-semibold">{set_title(@source)}</h3>
        <span :if={set_status_label(@source, @data)} id={"qa-set-#{@source}-status"}>
          <.status_badge kind={if set_ok?(@source, @data), do: "primary", else: "neutral"}>
            {set_status_label(@source, @data)}
          </.status_badge>
        </span>
        <span :if={!@data["graded"]} id={"qa-set-#{@source}-not-graded"}>
          <.status_badge dot>Not graded</.status_badge>
        </span>
        <.popover :if={@decide == :may} id={"qa-set-#{@source}-decide"} align="start" class="w-80">
          <:trigger
            size="sm"
            variant="soft"
            icon="hero-check-badge"
            class="h-6 min-h-0 px-2 py-0 text-xs"
          >
            Decide on v{@data["version"]}
          </:trigger>
          <:title>Intent set v{@data["version"]}</:title>
          <:description>
            {scenario_counts(@set.rows)} · digest {short_sha(@data["digest"])}
          </:description>
          <.form
            for={@form}
            id={"qa-set-#{@source}-decision-form"}
            phx-submit="decide_set"
            class="space-y-3"
          >
            <input type="hidden" name="digest" value={@data["digest"]} />
            <.input
              field={@form[:note]}
              type="textarea"
              label="Note (needed to reject)"
              maxlength="10000"
            />
            <div class="flex justify-end gap-2">
              <.button
                id={"qa-set-#{@source}-reject"}
                type="submit"
                name="answer"
                value="reject"
                variant="ghost"
                size="sm"
              >
                Reject
              </.button>
              <.button
                id={"qa-set-#{@source}-approve"}
                type="submit"
                name="answer"
                value="approve"
                variant="primary"
                size="sm"
                phx-disable-with="Saving…"
              >
                Approve v{@data["version"]}
              </.button>
            </div>
          </.form>
        </.popover>
        <span :if={@decide == :may_not} id={"qa-set-#{@source}-who"} class="text-xs text-muted">
          {@who}
        </span>
        <span id={"qa-set-#{@source}-tallies"} class="ml-auto flex flex-wrap items-center gap-2">
          <.status_badge :for={{priority, passed, total, kind} <- tallies(@set.rows)} kind={kind}>
            {String.capitalize(priority)} {passed}/{total}
          </.status_badge>
        </span>
      </div>

      <dl class="grid grid-cols-1 gap-4 border-t border-base-300 pt-3 sm:grid-cols-2 lg:grid-cols-4">
        <.fact label="Version" id={"qa-set-#{@source}-version"}>
          <span class="inline-flex flex-wrap items-center gap-1">
            <.tag>v{@data["version"]}</.tag>
            <.tag>{short_sha(@data["digest"])}</.tag>
          </span>
        </.fact>
        <.fact :if={@source == "diff"} label="Revision" id="qa-set-diff-revision">
          <.tag :if={@version && @version.front_matter["revision"]}>
            {short_sha(@version.front_matter["revision"])}
          </.tag>
          <:sub>
            {if @data["graded"], do: "Names the head", else: "Does not name the head"}
            <span :if={@data["baseline_version"]}>· baseline v{@data["baseline_version"]}</span>
          </:sub>
        </.fact>
        <.fact label="Uploaded" id={"qa-set-#{@source}-uploaded"}>
          <span :if={@version} class="font-mono">{format_time(@version.inserted_at)}</span>
          <:sub :if={@version}>
            {email(@emails, @version.account_user_id)}
            <span :if={@version.api_key}>· Key {@version.api_key.name}</span>
          </:sub>
        </.fact>
        <.fact label="Results from" id={"qa-set-#{@source}-run"}>
          <span :if={!@set.run_id} class="text-muted">No counted run</span>
          <span :if={@set.run_id} class="inline-flex flex-wrap items-center gap-1">
            <.tag>{short_sha(@set.run_id)}</.tag>
            <span :if={@set.run}>on</span>
            <.tag :if={@set.run}>{short_sha(@set.run.commit)}</.tag>
          </span>
          <:sub :if={@set.run}>
            Finished <span class="font-mono">{format_time(@set.run.finished_at)}</span>
          </:sub>
        </.fact>
      </dl>

      <div :if={!@data["graded"]} id={"qa-set-#{@source}-not-graded-note"}>
        <.notice kind="info">{not_graded_note(@source)}</.notice>
      </div>

      <.table
        id={"qa-set-#{@source}-scenarios"}
        rows={@set.rows}
        row_id={&"scenario-#{@source}-#{&1["id"]}"}
        row_open={&MapSet.member?(@open, {@source, &1["id"]})}
      >
        <:col :let={row} label="ID">
          <span class="inline-flex items-center gap-1">
            <.button
              id={"scenario-#{@source}-#{row["id"]}-toggle"}
              type="button"
              variant="ghost"
              size="sm"
              icon={
                if MapSet.member?(@open, {@source, row["id"]}),
                  do: "hero-chevron-down",
                  else: "hero-chevron-right"
              }
              phx-click="toggle_scenario"
              phx-value-source={@source}
              phx-value-id={row["id"]}
              aria-expanded={to_string(MapSet.member?(@open, {@source, row["id"]}))}
              aria-controls={
                MapSet.member?(@open, {@source, row["id"]}) &&
                  "scenario-#{@source}-#{row["id"]}-details"
              }
            >
              <span class="sr-only">
                {if MapSet.member?(@open, {@source, row["id"]}), do: "Hide", else: "Show"} details for {row[
                  "id"
                ]}
              </span>
            </.button>
            <.tag>{row["id"]}</.tag>
          </span>
        </:col>
        <:col :let={row} label="Scenario">
          <span class="break-words">{@set.names[row["id"]]}</span>
        </:col>
        <:col :let={row} label="Priority">{String.capitalize(row["priority"] || "")}</:col>
        <:col :let={row} label="Result">
          <.status_badge kind={result_kind(row["result"])}>
            {result_label(row["result"])}
          </.status_badge>
        </:col>
        <:details :let={row}>
          <.scenario_details
            dom_id={"scenario-#{@source}-#{row["id"]}"}
            section={@set.sections[row["id"]]}
            source={@source}
            scenario_id={row["id"]}
            run_id={row["run_id"]}
            detail={row["run_id"] && get_in(@set.details, [row["run_id"], row["id"]])}
            artifact_path={@artifact_path}
          />
        </:details>
      </.table>

      <div id={"qa-set-#{@source}-decisions"} class="space-y-2">
        <h4 class="font-mono text-xs font-semibold uppercase tracking-wide text-muted">
          Decisions on v{@data["version"]}
        </h4>
        <p :if={@set.decisions == []} class="text-sm text-muted">No decisions on this version.</p>
        <ul :if={@set.decisions != []} class="space-y-2">
          <li :for={decision <- @set.decisions} id={"decision-#{decision.id}"} class="text-sm">
            <span :if={decision.channel == "change" && decision.change_id && decision.change_version}>
              Approved with change <span class="font-mono">{decision.change_id} v{decision.change_version}</span>,
              moved to Ready for agent by {email(@emails, decision.account_user_id)}
            </span>
            <span :if={
              decision.channel == "change" && !(decision.change_id && decision.change_version)
            }>
              Approved with the change, moved to Ready for agent by {email(
                @emails,
                decision.account_user_id
              )}
            </span>
            <span :if={decision.channel != "change"}>
              {decision_verb(@source, decision.decision)} by {email(@emails, decision.account_user_id)}
            </span>
            <span
              id={"decision-#{decision.id}-channel"}
              class="whitespace-nowrap font-mono text-xs text-muted"
            >
              · {decision.channel} · {format_time(decision.inserted_at)}
            </span>
            <span
              :if={decision.channel == "change" && Decision.added(decision) != []}
              id={"decision-#{decision.id}-added"}
              class="block text-muted"
            >
              Added after the approval:
              <span class="font-mono text-base-content">{Enum.join(Decision.added(decision), ", ")}</span>
            </span>
            <span :if={decision.note} class="block break-words text-muted">“{decision.note}”</span>
          </li>
        </ul>
      </div>
    </section>
    """
  end

  attr :dom_id, :string, required: true
  attr :source, :string, required: true
  attr :scenario_id, :string, required: true
  attr :section, :any, required: true, doc: "`{:ok, text}`, `:unmatched` or nil"
  attr :run_id, :string, default: nil
  attr :detail, :map, default: nil
  attr :artifact_path, :any, required: true

  defp scenario_details(assigns) do
    {images, files} =
      Enum.split_with((assigns.detail && assigns.detail.evidence) || [], &image?/1)

    assigns = assign(assigns, images: images, files: files)

    ~H"""
    <div class="space-y-4">
      <%= case @section do %>
        <% {:ok, text} -> %>
          <div id={"#{@dom_id}-text"} class="scenario-markdown max-w-5xl">
            {ScenarioMarkdown.to_html(text)}
          </div>
        <% _unmatched -> %>
          <p id={"#{@dom_id}-unmatched"} class="text-sm text-muted">
            The text of this scenario could not be matched to the set file.
          </p>
      <% end %>

      <div id={"#{@dom_id}-result"} class="space-y-2 border-t border-base-300 pt-3">
        <h4 class="font-mono text-xs font-semibold uppercase tracking-wide text-muted">
          Run result
        </h4>
        <p :if={!@detail} id={"#{@dom_id}-no-result"} class="text-sm text-muted">
          No verification run result for this scenario.
        </p>
        <div :if={@detail} class="space-y-2">
          <p :if={@detail.failed_step} id={"#{@dom_id}-failed-step"} class="font-mono text-xs">
            Failed at {@detail.failed_step}
          </p>
          <p :if={@detail.reason} id={"#{@dom_id}-reason"} class="break-words text-sm">
            {@detail.reason}
          </p>
          <p
            :if={!@detail.failed_step and !@detail.reason and @detail.evidence == []}
            class="text-sm text-muted"
          >
            No failed step, reason or evidence recorded.
          </p>
          <ul :if={@images != []} id={"#{@dom_id}-gallery"} class="evidence-gallery">
            <li
              :for={artifact <- @images}
              id={"#{@dom_id}-evidence-#{artifact.id}"}
              class="evidence-shot"
            >
              <button
                id={"#{@dom_id}-thumb-#{artifact.id}"}
                type="button"
                class="evidence-thumb"
                phx-click="open_evidence"
                phx-value-source={@source}
                phx-value-id={@scenario_id}
                phx-value-artifact={artifact.id}
                aria-label={"View #{artifact.path || artifact.id} full size"}
              >
                <img src={@artifact_path.(@run_id, artifact.id)} alt="" loading="lazy" />
              </button>
              <span class="flex items-center justify-between gap-1">
                <span class="evidence-caption" title={artifact.path || artifact.id}>
                  {Path.basename(artifact.path || artifact.id)}
                </span>
                <.link
                  id={"#{@dom_id}-evidence-#{artifact.id}-download"}
                  class="evidence-download"
                  href={@artifact_path.(@run_id, artifact.id) <> "?download=1"}
                  aria-label={"Download #{artifact.path || artifact.id}"}
                  title="Download"
                >
                  <.icon name="hero-arrow-down-tray" class="size-4" />
                </.link>
              </span>
            </li>
          </ul>
          <ul :if={@files != []} id={"#{@dom_id}-evidence"} class="evidence-files">
            <li
              :for={artifact <- @files}
              id={"#{@dom_id}-evidence-#{artifact.id}"}
              class="evidence-file"
            >
              <button
                :if={EvidencePreview.kind(artifact)}
                id={"#{@dom_id}-view-#{artifact.id}"}
                type="button"
                class="evidence-file-name evidence-file-view"
                phx-click="open_evidence"
                phx-value-source={@source}
                phx-value-id={@scenario_id}
                phx-value-artifact={artifact.id}
                aria-label={"View #{artifact.path || artifact.id}"}
              >
                <.evidence_file_name artifact={artifact} />
              </button>
              <span :if={!EvidencePreview.kind(artifact)} class="evidence-file-name">
                <.evidence_file_name artifact={artifact} />
              </span>
              <span :if={artifact.expired} class="flex-none px-2">
                <.status_badge>Expired</.status_badge>
              </span>
              <.link
                :if={!artifact.expired}
                id={"#{@dom_id}-evidence-#{artifact.id}-download"}
                class="evidence-download"
                href={@artifact_path.(@run_id, artifact.id) <> "?download=1"}
                aria-label={"Download #{artifact.path || artifact.id}"}
                title="Download"
              >
                <.icon name="hero-arrow-down-tray" class="size-4" />
              </.link>
            </li>
          </ul>
        </div>
      </div>
    </div>
    """
  end

  attr :artifact, :map, required: true

  defp evidence_file_name(assigns) do
    path = assigns.artifact.path || assigns.artifact.id
    name = Path.basename(path)

    assigns =
      assign(assigns,
        name: name,
        folder: String.replace_suffix(path, name, ""),
        icon:
          case EvidencePreview.kind(assigns.artifact) do
            :video -> "hero-film"
            :text -> "hero-document-text"
            _none -> "hero-document"
          end
      )

    ~H"""
    <.icon name={@icon} class="size-4 flex-none text-muted" />
    <span class="min-w-0 [overflow-wrap:anywhere]"><span class="text-muted">{@folder}</span>{@name}</span>
    """
  end

  attr :box, :map, required: true
  attr :artifact_path, :any, required: true

  defp evidence_lightbox(assigns) do
    item = Enum.at(assigns.box.items, assigns.box.index)

    assigns =
      assign(assigns,
        item: item,
        kind: EvidencePreview.kind(item),
        name: item.path || item.id,
        src: assigns.artifact_path.(assigns.box.run_id, item.id),
        count: length(assigns.box.items)
      )

    assigns = assign(assigns, status: evidence_status(assigns.kind, assigns.box.text))

    ~H"""
    <.editor_dialog id="evidence-lightbox" title={@name} on_cancel="close_evidence" size="lg">
      <div class="space-y-4">
        <p id="evidence-lightbox-status" role="status" class="sr-only">
          {@name}, {@box.index + 1} of {@count}. {@status}
        </p>
        <%!-- It stays through every step, so the keyboard focus it holds does too. --%>
        <div
          id="evidence-lightbox-stage"
          class={["evidence-stage", @kind == :text && "evidence-stage-text"]}
          tabindex="0"
          role="region"
          aria-label={@name}
          aria-describedby="evidence-lightbox-status"
          data-item={@item.id}
          phx-hook=".EvidenceStage"
        >
          <img
            :if={@kind == :image}
            id="evidence-lightbox-image"
            src={@src}
            alt={@name}
            class="evidence-full"
          />
          <video
            :if={@kind == :video}
            id={"evidence-lightbox-video-#{@item.id}"}
            src={@src}
            aria-label={@name}
            class="evidence-full"
            controls
            playsinline
            preload="metadata"
          ></video>
          <.evidence_text :if={@kind == :text} name={@name} text={@box.text} />
        </div>
        <script :type={Phoenix.LiveView.ColocatedHook} name=".EvidenceStage">
          // Starts each file at its top. The arrow keys step to another file, or
          // seek in a video; the player seeks by itself when it has the focus.
          // With a modifier they are the browser's, such as to extend a selection.
          export default {
            mounted() {
              this.item = this.el.dataset.item;
              this.onKey = (e) => {
                const by = { ArrowLeft: -5, ArrowRight: 5 }[e.key];
                if (!by || e.shiftKey || e.altKey || e.ctrlKey || e.metaKey) return;
                const video = this.el.querySelector("video");
                if (!video) this.pushEvent("evidence_key", { key: e.key });
                else if (e.target !== video) video.currentTime += by;
              };
              window.addEventListener("keydown", this.onKey);
            },
            updated() {
              if (this.item !== this.el.dataset.item) this.el.scrollTop = 0;
              this.item = this.el.dataset.item;
            },
            destroyed() {
              window.removeEventListener("keydown", this.onKey);
            }
          }
        </script>
        <div class="flex flex-wrap items-center justify-between gap-3">
          <div :if={@count > 1} class="flex items-center gap-2">
            <.button
              id="evidence-lightbox-prev"
              type="button"
              variant="ghost"
              size="sm"
              icon="hero-chevron-left"
              phx-click="step_evidence"
              phx-value-by="-1"
            >
              <span class="sr-only">Previous file</span>
            </.button>
            <span id="evidence-lightbox-position" class="font-mono text-xs text-muted">
              {@box.index + 1} of {@count}
            </span>
            <.button
              id="evidence-lightbox-next"
              type="button"
              variant="ghost"
              size="sm"
              icon="hero-chevron-right"
              phx-click="step_evidence"
              phx-value-by="1"
            >
              <span class="sr-only">Next file</span>
            </.button>
          </div>
          <.text_link
            id="evidence-lightbox-original"
            href={@src}
            target="_blank"
            rel="noopener"
          >
            Open original
          </.text_link>
        </div>
      </div>
    </.editor_dialog>
    """
  end

  # What a screen reader hears after the file's name and position.
  defp evidence_status(:text, :loading), do: "Loading."
  defp evidence_status(:text, {:ok, _text}), do: "Loaded."
  defp evidence_status(:text, {:error, reason}), do: evidence_error(reason)
  defp evidence_status(_kind, _text), do: nil

  defp evidence_error(:binary),
    do: "This file isn't text, so it can't be shown here. Open the original instead."

  defp evidence_error(:not_found),
    do: "This file is no longer stored. Reload the page to see which files are left."

  defp evidence_error(_reason),
    do: "The preview couldn't be loaded. Close it and open the file again, or open the original."

  attr :name, :string, required: true

  attr :text, :any,
    required: true,
    doc: "`EvidencePreview.text/3`'s result, `:loading` until it arrives"

  defp evidence_text(assigns) do
    ~H"""
    <%= case @text do %>
      <% :loading -> %>
        <p id="evidence-lightbox-loading" class="text-center text-sm text-muted">
          Loading {Path.basename(@name)}…
        </p>
      <% {:ok, %{text: text, truncated: truncated}} -> %>
        <p :if={truncated} id="evidence-lightbox-truncated" class="evidence-truncated">
          Only the first {EvidencePreview.limit_label()} is shown. Open the original to read the rest.
        </p>
        <%!-- Not a pre: HTML drops a newline that starts one. --%>
        <div id="evidence-lightbox-text" class="evidence-text" phx-no-format>{text}</div>
      <% {:error, reason} -> %>
        <.notice kind={if reason == :binary, do: "neutral", else: "warning"}>
          {evidence_error(reason)}
        </.notice>
    <% end %>
    """
  end

  defp artifact_path(account, project, run_id, artifact_id),
    do:
      ~p"/dashboard/accounts/#{account.slug}/projects/#{project.slug}/verify-runs/#{run_id}/artifacts/#{artifact_id}"

  attr :label, :string, required: true
  attr :rest, :global
  slot :inner_block, required: true
  slot :sub

  defp fact(assigns) do
    ~H"""
    <div class="min-w-0" {@rest}>
      <dt class="font-mono text-[0.6875rem] font-semibold uppercase tracking-wider text-muted">
        {@label}
      </dt>
      <dd class="mt-1 break-words text-xs">{render_slot(@inner_block)}</dd>
      <dd :for={sub <- @sub} class="mt-1 break-words text-xs text-muted">{render_slot(sub)}</dd>
    </div>
    """
  end

  defp set_title("intent"), do: "Intent set"
  defp set_title("diff"), do: "Diff set"

  defp set_ok?("intent", set), do: set["approved"] == true
  defp set_ok?("diff", set), do: set["accepted"] == true

  defp set_status_label("intent", %{"approved" => approved}),
    do: if(approved, do: "Approved", else: "Not approved")

  defp set_status_label("intent", _set), do: nil

  defp set_status_label("diff", set),
    do: if(set["accepted"], do: "Accepted", else: "Not accepted")

  defp not_graded_note("intent"),
    do:
      "Not graded. No verification run counts until the current version of the intent set is approved."

  defp not_graded_note("diff"),
    do:
      "Not graded. The set's revision does not name the head, so no verification run counts until a diff set for the head is uploaded."

  defp tallies(rows) do
    for priority <- ~w(must should could),
        of_priority = Enum.filter(rows, &(&1["priority"] == priority)),
        of_priority != [] do
      passed = Enum.count(of_priority, &(&1["result"] == "passed"))
      total = length(of_priority)
      {priority, passed, total, tally_kind(of_priority, passed, total)}
    end
  end

  defp tally_kind(rows, passed, total) do
    cond do
      Enum.any?(rows, &(&1["result"] == "failed")) -> "error"
      passed == total -> "primary"
      true -> "neutral"
    end
  end

  defp result_label(result), do: Map.get(@results, result, "No result")

  defp result_kind("passed"), do: "primary"
  defp result_kind("failed"), do: "error"
  defp result_kind(_result), do: "neutral"

  defp decision_verb(_source, "reject"), do: "Rejected"
  defp decision_verb("diff", "approve"), do: "Accepted"
  defp decision_verb(_source, "approve"), do: "Approved"

  defp run_mark_label(mark), do: Map.fetch!(@run_marks, mark)

  defp set_version_label(%{source: source, version: nil}), do: String.capitalize(source)
  defp set_version_label(%{source: source, version: v}), do: "#{String.capitalize(source)} v#{v}"

  defp result_counts(counts),
    do: "#{counts["passed"]} passed · #{counts["failed"]} failed · #{counts["not_run"]} not run"

  # A required workflow counts as passed only when the verdict qualified it.
  # Verdicts stored before assessments fall back to the judged run's outcome.
  defp required_passed(rows) do
    required = Enum.filter(rows, & &1.required)

    passed =
      Enum.count(required, fn
        %{state: nil, run: %{outcome: "passed"}} -> true
        %{state: state} -> state == "qualified"
      end)

    "#{passed} of #{length(required)} required passed"
  end

  defp door_label("one_way"), do: "One-way door"
  defp door_label("two_way"), do: "Two-way door"
  defp door_label(other), do: other

  defp plural(list, one, many) do
    case if(is_list(list), do: length(list), else: 0) do
      1 -> "1 #{one}"
      n -> "#{n} #{many}"
    end
  end

  defp kind_label(kind), do: Map.get(@kinds, kind, kind)
  defp kind_explainer(kind), do: Map.get(@kind_explainers, kind)
  defp confirm_kind?(kind), do: kind in @confirm_kinds

  defp answer_label(%{kind: "diff_only_set"}, "approve"), do: "Confirm these scenarios"
  defp answer_label(%{kind: "diff_only_set"}, "request_change"), do: "Ask for more scenarios"

  defp answer_label(%{kind: "unproven_claim"} = item, "approve"),
    do: if(claim_count(item) == 1, do: "Confirm the claim", else: "Confirm the claims")

  defp answer_label(%{kind: "unproven_claim"}, "request_change"), do: "Ask for stronger proof"
  defp answer_label(_item, answer), do: Map.fetch!(@answer_labels, answer)

  defp unapprove_label(%{kind: "question"}), do: "Withdraw choice"

  defp unapprove_label(item),
    do: if(confirm_kind?(item.kind), do: "Withdraw confirmation", else: "Unapprove")

  defp dialog_title(item, answer) do
    if confirm_kind?(item.kind),
      do: answer_label(item, answer),
      else: "#{answer_label(item, answer)}: #{kind_label(item.kind)}"
  end

  defp claim_count(item), do: length(item.data[:claims] || [])

  # What a confirm kind's card says the reviewer decides, in place of the
  # verdict reason's message.
  defp explanation(%{kind: "diff_only_set", data: data}) do
    count = length(data[:scenarios] || [])
    set = if data[:version], do: "diff set v#{data[:version]}", else: "the diff set"

    written =
      case {count, data[:graded] == true} do
        {1, true} -> "The 1 scenario in #{set} was written with the change and grades it."
        {1, false} -> "The 1 scenario in #{set} was written with the change."
        {n, true} -> "The #{n} scenarios in #{set} were written with the change and grade it."
        {n, false} -> "The #{n} scenarios in #{set} were written with the change."
      end

    "No scenarios were approved before this change was built. " <>
      written <> " A person decides whether they are enough."
  end

  defp explanation(%{kind: "unproven_claim", data: data} = item) do
    wanted = Map.get(@proof_wanted, data[:min_proof_level], data[:min_proof_level])

    case claim_count(item) do
      1 ->
        "1 claim about why the change is safe has less proof than the policy asks for. " <>
          "The policy wants it backed by #{wanted}. " <>
          "A person decides whether the claim holds."

      n ->
        "#{n} claims about why the change is safe have less proof than the policy asks for. " <>
          "The policy wants each backed by #{wanted}. " <>
          "A person decides whether the claims hold; one answer covers all of them."
    end
  end

  defp proof_meaning(level), do: List.keyfind(@proof_meanings, level, 0, {level, nil}) |> elem(1)

  defp proof_text(level) do
    case proof_meaning(level) do
      nil -> level
      meaning -> "#{level} (#{meaning})"
    end
  end

  defp proof_legend,
    do: Enum.map_join(@proof_meanings, ", ", fn {level, meaning} -> "#{level} (#{meaning})" end)

  defp answer_verb(%{answer: "approve"}), do: "Approved"
  defp answer_verb(%{answer: "reject"}), do: "Rejected"
  defp answer_verb(%{answer: "request_change"}), do: "Change requested"
  defp answer_verb(%{answer: "choose", option: option}), do: "Chose #{option}"

  defp task_verb(%{kind: "diff_only_set", answer: "request_change"}),
    do: "More scenarios requested"

  defp task_verb(%{kind: "unproven_claim", answer: "request_change"}),
    do: "Stronger proof requested"

  defp task_verb(task), do: answer_verb(task)

  defp note_required?(answer), do: answer in ~w(reject request_change)

  # Why a recorded merge approval no longer counts, naming its author, and
  # what the builder needs instead. A handoff never moves the approval.
  defp lapsed_approval({:lapsed, reason}, author) do
    why =
      case reason do
        :not_orchestrator -> "#{author} is no longer the project's orchestrator"
        :admin -> "#{author} is now an owner or admin and cannot act as the orchestrator"
        {setting, value} -> "the review policy's orchestrator.#{setting} is now #{value}"
      end

    "This approval by #{author} no longer counts: #{why}. " <>
      "Before merging, get a person's merge approval."
  end

  defp email(emails, account_user_id),
    do: Map.get(emails, account_user_id, "a former member")

  defp item_dom_id(item), do: "item-" <> String.replace(item.id, ":", "-")

  defp run_path(account, project, run),
    do: ~p"/dashboard/accounts/#{account.slug}/projects/#{project.slug}/runs/#{run.run_id}"

  defp show_path(account, project, number),
    do: ~p"/dashboard/accounts/#{account.slug}/projects/#{project.slug}/change-requests/#{number}"

  defp change_path(account, project, change_id),
    do: ~p"/dashboard/accounts/#{account.slug}/projects/#{project.slug}/changes/#{change_id}"

  defp subject_context(assigns) do
    %{
      names: Map.new((assigns.evidence && assigns.evidence.sets) || [], &{&1.source, &1.names}),
      item_ids: MapSet.new((assigns.packet && assigns.packet.items) || [], & &1.id),
      parent_path: &show_path(assigns.current_account, assigns.project, &1),
      resolution_commit: assigns.resolution_commit
    }
  end

  # The merged commit of the conflict resolution that applies now, or that
  # applied when the change request merged.
  defp resolution_commit(%{state: "merged", merged_resolution: %{"commit" => commit}}),
    do: commit

  defp resolution_commit(change_request) do
    case MergeLeases.applying_resolution(change_request) do
      nil -> nil
      resolution -> resolution.commit
    end
  end

  defp plural_count(1, one, _many), do: "1 #{one}"
  defp plural_count(n, _one, many), do: "#{n} #{many}"

  @bulk_kinds ~w(unmapped_area undriven_feature)

  # The items "Approve all" covers: the group's unanswered ones the member
  # may answer, in the kinds that offer it.
  defp bulk_items(%{kind: kind} = group, rights) when kind in @bulk_kinds,
    do: Enum.filter(group.items, &(&1.answer == nil and may_answer?(&1, rights)))

  defp bulk_items(_group, _rights), do: []

  # Whether the item offers the Approve split button, Unapprove or neither.
  # Set approvals record a set decision on approve, which a withdrawal
  # could not undo, so they offer no Unapprove.
  defp approvable?(item),
    do: "approve" in item.answers and (item.answer == nil or item.answer.answer != "approve")

  # A current approve or choose is withdrawn rather than given again; set
  # approvals record a decision a withdrawal could not undo.
  defp withdrawable?(%{answer: %{answer: answer}, kind: kind}),
    do: answer in ~w(approve choose) and kind not in @approval_kinds

  defp withdrawable?(_item), do: false

  defp reapplicable?(%{earlier_answer: %{reapplicable: true}}), do: true
  defp reapplicable?(_item), do: false

  # The items the member may re-apply an earlier answer to, in page order.
  defp reapplicable_items(nil, _rights), do: []

  defp reapplicable_items(packet, rights) do
    for group <- item_groups(packet),
        item <- group.items,
        reapplicable?(item) and may_answer?(item, rights),
        do: item
  end

  # The items the bulk re-apply covers: re-applicable ones whose paths are
  # known unchanged and whose content did not change (never true or nil).
  defp bulk_reapply_items(packet, rights) do
    packet
    |> reapplicable_items(rights)
    |> Enum.filter(
      &match?(
        %{changed_since: %{item_paths_changed: false}, content_changed: false},
        &1.earlier_answer
      )
    )
  end

  defp reapply_label(%{kind: "unproven_claim"} = item),
    do: "#{answer_label(item, "approve")} again"

  defp reapply_label(%{earlier_answer: %{answer: %{answer: "choose"}}}), do: "Re-apply choice"
  defp reapply_label(_item), do: "Re-apply approval"

  defp reapply_subject(%{kind: "open_item", data: data}),
    do: Enum.join(Enum.reject([data[:risk], data[:location]], &is_nil/1), " · ")

  defp reapply_subject(%{kind: "question", data: data}), do: data[:text]

  defp reapply_subject(%{kind: "code_review", data: data}),
    do: "#{review_outcome(data)} · #{short_sha(data.commit)} · #{data.reviewer.name}"

  defp reapply_subject(item), do: bulk_line(item)

  # "Approved by t@x at a1b2c3d · 2026-…" for an item's earlier answer,
  # in its kind's own verbs.
  defp earlier_line(%{earlier_answer: %{answer: answer}} = item, emails) do
    verb =
      if answer.answer == "choose",
        do: answer_verb(answer),
        else: state_label(%{item | answer: answer})

    "#{verb} by #{email(emails, answer.account_user_id)} at #{short_sha(answer.head)} · #{format_time(answered_at(answer))}"
  end

  defp reapplied_by(user_emails, %{"answered_by" => %{"user_id" => user_id}}),
    do: Map.get(user_emails, user_id, "a former member")

  defp reapplied_by(_user_emails, _reapplied_from), do: "a former member"

  defp changed_since_text(%{changed_since: nil, answer: answer}),
    do:
      "Can't tell what changed since #{short_sha(answer.head)}: its commits are not in this head's history."

  defp changed_since_text(%{changed_since: %{commits: n, item_paths_changed: changed}}) do
    commits = plural_count(n, "commit", "commits")

    case changed do
      false -> "Its files are unchanged in #{commits} since."
      true -> "Its files changed in #{commits} since."
      nil -> "#{commits} since; can't tell whether its files changed."
    end
  end

  attr :item, :map, required: true
  attr :emails, :map, required: true

  defp earlier_answer(assigns) do
    ~H"""
    <div
      id={"#{item_dom_id(@item)}-earlier"}
      class="mt-2 space-y-0.5 border-l-2 border-base-300 pl-2 font-mono text-xs text-muted"
    >
      <p>
        <span class="font-sans font-medium">Earlier answer:</span>
        {earlier_line(@item, @emails)}
      </p>
      <p
        :if={@item.earlier_answer.answer.note}
        class="break-words font-sans text-sm italic"
      >
        “{@item.earlier_answer.answer.note}”
      </p>
      <p id={"#{item_dom_id(@item)}-changed-since"} class="font-sans">
        {changed_since_text(@item.earlier_answer)}
      </p>
      <p
        :if={@item.earlier_answer.content_changed == true}
        id={"#{item_dom_id(@item)}-content-changed"}
        class="font-sans font-medium text-base-content"
      >
        The item itself changed since then.
      </p>
    </div>
    """
  end

  attr :item, :map, required: true
  attr :head, :string, required: true

  defp unapprove_button(assigns) do
    ~H"""
    <.button
      id={"#{item_dom_id(@item)}-unapprove"}
      type="button"
      variant="outline"
      size="sm"
      class="ui-button-muted"
      phx-click="unapprove"
      phx-value-item={@item.id}
      phx-value-head={@head}
      phx-disable-with={if confirm_kind?(@item.kind), do: "Withdrawing…", else: "Unapproving…"}
      aria-label={"#{unapprove_label(@item)}: #{kind_label(@item.kind)}"}
    >
      {unapprove_label(@item)}
    </.button>
    """
  end

  attr :question, :map, required: true
  attr :emails, :map, required: true

  defp builder_question(assigns) do
    assigns =
      assign(assigns,
        id: "question-#{assigns.question.id}",
        answered?: assigns.question.answered_at != nil
      )

    ~H"""
    <li
      id={@id}
      data-state={if @answered?, do: "answered", else: "open"}
      class="grid gap-x-4 gap-y-2 py-4 first:pt-0 last:pb-0 sm:grid-cols-[9.5rem_minmax(0,1fr)]"
    >
      <div id={"#{@id}-state"} class="flex flex-wrap items-center gap-2 sm:flex-col sm:items-start">
        <.status_badge kind={if @answered?, do: "primary", else: "neutral"} dot>
          {if @answered?, do: "Answered", else: "Open"}
        </.status_badge>
        <.status_badge
          :if={@question.risk == "risky"}
          kind={if @answered?, do: "neutral", else: "error"}
        >
          Risky
        </.status_badge>
      </div>
      <div class="min-w-0 space-y-3">
        <div class="space-y-1">
          <.submitted_text
            id={"#{@id}-text"}
            label="Question"
            text={@question.question}
            class="font-medium"
          />
          <p class="break-words text-xs text-muted">
            Asked by {email(@emails, @question.asked_by_account_user_id)}
            <span class="whitespace-nowrap font-mono">· {format_time(@question.inserted_at)}</span>
          </p>
        </div>
        <div :if={@question.recommendation} class="space-y-1">
          <p class="text-xs text-muted">Recommendation</p>
          <.submitted_text
            id={"#{@id}-recommendation"}
            label="Recommendation"
            text={@question.recommendation}
          />
        </div>
        <div
          :if={@answered?}
          id={"#{@id}-answer"}
          class="space-y-1 border-l-2 border-base-300 pl-3"
        >
          <p class="break-words text-xs text-muted">
            Answered by {if @question.by_orchestrator, do: "the orchestrator, "}{email(
              @emails,
              @question.answered_by_account_user_id
            )} <span class="whitespace-nowrap font-mono">· {format_time(@question.answered_at)}</span>
          </p>
          <.submitted_text id={"#{@id}-answer-text"} label="Answer" text={@question.answer} />
          <div :if={@question.note} class="space-y-1 pt-2">
            <p class="text-xs text-muted">Note</p>
            <.submitted_text id={"#{@id}-note"} label="Note" text={@question.note} />
          </div>
        </div>
      </div>
    </li>
    """
  end

  attr :id, :string, required: true
  attr :label, :string, required: true, doc: "names the box when the text scrolls"
  attr :text, :string, required: true
  attr :class, :any, default: nil

  # A text an API key sent, as plain text with its own line breaks. A long
  # one scrolls in a box of its own, which takes keyboard focus.
  defp submitted_text(assigns) do
    assigns = assign(assigns, long?: long_text?(assigns.text))

    ~H"""
    <div
      id={@id}
      class={[
        "whitespace-pre-wrap text-sm wrap-anywhere",
        @long? && "max-h-64 overflow-y-auto rounded border border-base-300 p-2",
        @class
      ]}
      role={@long? && "region"}
      tabindex={@long? && "0"}
      aria-label={@long? && @label}
      phx-no-format
    >{@text}</div>
    """
  end

  defp long_text?(text),
    do: String.length(text) > 1_200 or length(String.split(text, "\n")) > 12

  defp other_answers(%{answer: nil} = item), do: item.answers
  defp other_answers(item), do: Enum.reject(item.answers, &(&1 == item.answer.answer))

  attr :path, :string, required: true

  # A path that may wrap after each slash instead of inside a name.
  defp path_text(assigns) do
    assigns = assign(assigns, parts: String.split(assigns.path, "/"))

    ~H"""
    <span :for={{part, i} <- Enum.with_index(@parts)}>{if i > 0, do: "/"}<wbr :if={i > 0} />{part}</span>
    """
  end

  defp item_state(%{answer: nil}), do: "open"
  defp item_state(%{answer: %{answer: answer}}) when answer in ~w(approve choose), do: "cleared"
  defp item_state(_item), do: "changes"

  defp state_kind(item) do
    case item_state(item) do
      "open" -> "neutral"
      "cleared" -> "primary"
      "changes" -> "error"
    end
  end

  defp state_label(%{answer: nil}), do: "Needs an answer"

  defp state_label(%{kind: "diff_only_set", answer: %{answer: "approve"}}),
    do: "Scenarios confirmed"

  defp state_label(%{kind: "diff_only_set", answer: %{answer: "request_change"}}),
    do: "Asked for scenarios"

  defp state_label(%{kind: "unproven_claim", answer: %{answer: "approve"}} = item),
    do: if(claim_count(item) == 1, do: "Claim confirmed", else: "Claims confirmed")

  defp state_label(%{kind: "unproven_claim", answer: %{answer: "request_change"}}),
    do: "Asked for proof"

  defp state_label(%{answer: %{answer: "approve"}}), do: "Approved"
  defp state_label(%{answer: %{answer: "choose"}}), do: "Chosen"
  defp state_label(%{answer: %{answer: "reject"}}), do: "Rejected"
  defp state_label(%{answer: %{answer: "request_change"}}), do: "Change requested"

  # The packet's items by kind, in the order each kind first appears, with
  # unanswered items first in each group.
  defp item_groups(nil), do: []

  defp item_groups(packet) do
    by_kind = Enum.group_by(packet.items, & &1.kind)

    for kind <- packet.items |> Enum.map(& &1.kind) |> Enum.uniq() do
      items = Enum.sort_by(by_kind[kind], &(&1.answer != nil))
      messages = items |> Enum.map(& &1.message) |> Enum.uniq()

      %{
        kind: kind,
        items: items,
        message: if(match?([_], messages), do: hd(messages)),
        cleared: Enum.count(items, &(&1.answer && &1.answer.answer in ~w(approve choose)))
      }
    end
  end

  defp summary_label(group), do: ReasonText.count_label(group.kind, length(group.items))

  # A line's phrases; the needs-review line on an active change request
  # starts with the item counts, each linking to its review group.
  defp verdict_phrases(%{outcome: "needs_review", phrases: phrases}, summary),
    do:
      for(
        group <- summary,
        do: %{
          id: "summary-#{group.kind}",
          text: summary_label(group),
          href: "#review-group-#{group.kind}"
        }
      ) ++ phrases

  defp verdict_phrases(line, _summary), do: line.phrases

  # The verdict panel's summary: one line of phrases per outcome, blocked
  # first, and one sentence per reason for the list below. On an active
  # change request, a needs-review reason that a review item holds is
  # counted from the items (`@summary`) and has no sentence. At a
  # mergeable merge, needs-review reasons fold into `cleared`.
  @outcomes ~w(blocked pending needs_review)

  defp verdict_summary(nil, _packet, _ctx), do: %{lines: [], sentences: [], cleared: []}

  defp verdict_summary(shown, packet, ctx) do
    item_rules = MapSet.new((packet && packet.items) || [], & &1.rule)
    {cleared, reasons} = Enum.split_with(shown.reasons, &folded?(&1, shown, packet))

    rest =
      reasons
      |> Enum.reject(&(packet != nil and item_reason?(&1, item_rules)))
      |> Enum.sort_by(&Enum.find_index(@outcomes, fn o -> o == &1["outcome"] end))

    lines =
      for outcome <- @outcomes,
          reasons = Enum.filter(rest, &(&1["outcome"] == outcome)),
          reasons != [] or (outcome == "needs_review" and packet != nil),
          do: %{outcome: outcome, phrases: ReasonText.phrases(reasons, ctx)}

    sentences =
      for reason <- rest,
          do: reason |> ReasonText.sentence(ctx) |> Map.put(:rule, reason["rule"])

    %{lines: lines, sentences: sentences, cleared: ReasonText.phrases(cleared, ctx)}
  end

  # At a mergeable merge every needs-review reason was cleared by review.
  defp folded?(%{"outcome" => "needs_review"}, %{state: "mergeable"}, nil), do: true
  defp folded?(_reason, _shown, _packet), do: false

  defp item_reason?(%{"outcome" => "needs_review", "rule" => rule}, item_rules),
    do: MapSet.member?(item_rules, rule)

  defp item_reason?(_reason, _item_rules), do: false

  defp bulk_line(%{kind: "undriven_feature", data: data}),
    do: Enum.join(Enum.filter([data[:title], data[:id]], & &1), " · ")

  defp bulk_line(%{data: %{paths: [_ | _] = paths}}), do: Enum.join(paths, ", ")
  defp bulk_line(item), do: Enum.join(item.subject, " ")

  attr :item, :map, required: true
  attr :names, :map, required: true
  attr :files, :list, default: nil, doc: "the head's diff files while their list is open"

  defp item_subject(%{item: %{kind: "unmapped_area"}} = assigns) do
    ~H"""
    <code
      :for={path <- @item.data[:paths] || @item.subject}
      id={"#{item_dom_id(@item)}-subject"}
      class="block break-words font-mono text-xs"
    >
      <.path_text path={path} />
    </code>
    """
  end

  defp item_subject(%{item: %{kind: "undriven_feature"}} = assigns) do
    ~H"""
    <div id={"#{item_dom_id(@item)}-subject"} class="space-y-1 text-sm">
      <p class="break-words font-medium">
        {@item.data[:title] || @item.data[:id]}
        <.tag>{@item.data[:id]}</.tag>
      </p>
      <p :for={path <- @item.data[:paths] || []} class="break-words font-mono text-xs text-muted">
        <.path_text path={path} />
      </p>
    </div>
    """
  end

  defp item_subject(%{item: %{kind: "sensitive_path"}} = assigns) do
    ~H"""
    <div id={"#{item_dom_id(@item)}-subject"} class="space-y-1 text-sm">
      <p>
        Pattern
        <.tag>{@item.data[:glob]}</.tag>
      </p>
      <p :for={file <- @item.data[:files] || []} class="flex flex-wrap items-baseline gap-2">
        <code class="break-words font-mono text-xs"><.path_text path={file.path} /></code>
        <span class="whitespace-nowrap font-mono text-xs text-muted">
          +{file.additions} −{file.deletions}
        </span>
      </p>
    </div>
    """
  end

  defp item_subject(%{item: %{kind: "merge_conflict_resolved"}} = assigns) do
    ~H"""
    <div id={"#{item_dom_id(@item)}-subject"} class="space-y-1 text-sm">
      <p :if={@item.data[:glob]}>
        Pattern
        <.tag>{@item.data[:glob]}</.tag>
      </p>
      <p :if={!@item.data[:glob]} class="break-words font-medium">
        {@item.data[:title] || @item.data[:id]}
        <.tag>{@item.data[:id]}</.tag>
      </p>
      <p :for={path <- @item.data[:paths] || []} class="break-words font-mono text-xs">
        <.path_text path={path} />
      </p>
      <p :if={@item.data[:commit]} class="text-xs text-muted">
        Resolved in merge commit
        <.tag>{short_sha(@item.data[:commit])}</.tag>
      </p>
    </div>
    """
  end

  defp item_subject(%{item: %{kind: "code_review", data: data}} = assigns) do
    %{blocker: blockers, should_fix: should_fix, note: notes} = data.finding_counts

    assigns =
      assign(assigns,
        id: item_dom_id(assigns.item),
        data: data,
        counts: review_counts(blockers, should_fix, notes)
      )

    ~H"""
    <div id={"#{@id}-subject"} class="space-y-1 text-sm">
      <p class="flex flex-wrap items-center gap-x-2 gap-y-1">
        <span class="font-medium">{review_outcome(@data)}</span>
        <.tag>{short_sha(@data.commit)}</.tag>
        <span :if={@data.dirty} class="text-xs text-muted">Read uncommitted code</span>
      </p>
      <p class="font-mono text-xs text-muted">
        {Enum.map_join(@counts, " · ", fn {count, one, many} -> plural_count(count, one, many) end)}
      </p>
      <p class="text-xs text-muted wrap-anywhere">
        Reviewer {@data.reviewer.name}{if @data.reviewer[:model], do: " · #{@data.reviewer.model}"} (self-reported)
      </p>
      <.link
        id={"#{@id}-review"}
        href={"#code-review-#{@data.review_id}"}
        phx-click="open_code_review"
        phx-value-id={@data.review_id}
        class="inline-block text-xs underline decoration-base-300 underline-offset-2 hover:decoration-current"
      >
        Read the review
      </.link>
    </div>
    """
  end

  defp item_subject(%{item: %{kind: "one_way_door"}} = assigns) do
    ~H"""
    <p
      :if={@item.data[:door_reason]}
      id={"#{item_dom_id(@item)}-subject"}
      class="break-words text-sm font-medium"
    >
      {@item.data[:door_reason]}
    </p>
    """
  end

  defp item_subject(%{item: %{kind: "question"}} = assigns) do
    ~H"""
    <p id={"#{item_dom_id(@item)}-subject"} class="break-words text-sm font-medium">
      {@item.data[:text]}
    </p>
    """
  end

  defp item_subject(%{item: %{kind: "open_item"}} = assigns) do
    ~H"""
    <p id={"#{item_dom_id(@item)}-risk"} class="break-words text-sm font-medium">
      {@item.data[:risk]}
      <span :if={@item.data[:location]} class="block font-mono text-xs text-muted">
        {@item.data[:location]}
      </span>
    </p>
    """
  end

  defp item_subject(%{item: %{kind: kind, subject: [source, id]}} = assigns)
       when kind in ~w(failed_scenario not_run) do
    assigns = assign(assigns, source: source, id: id, name: assigns.names[source][id])

    ~H"""
    <p id={"#{item_dom_id(@item)}-subject"} class="break-words text-sm">
      <.link
        :if={@name}
        href={"#scenario-#{@source}-#{@id}"}
        class="underline decoration-base-300 underline-offset-2 hover:decoration-current"
      >
        {set_title(@source)} · scenario {@id}: {@name}
      </.link>
      <span :if={!@name}>{set_title(@source)} · scenario {@id}</span>
    </p>
    <p
      :if={@item.data[:reason]}
      id={"#{item_dom_id(@item)}-result"}
      class="break-words text-sm font-medium"
    >
      {@item.data[:reason]}
      <span :if={@item.data[:failed_step]} class="block font-mono text-xs text-muted">
        Failed at {@item.data[:failed_step]}
      </span>
    </p>
    """
  end

  defp item_subject(%{item: %{kind: "unproven_claim"}} = assigns) do
    assigns = assign(assigns, id: item_dom_id(assigns.item))

    ~H"""
    <div id={"#{@id}-subject"} class="space-y-3 text-sm">
      <ul class="space-y-3">
        <li
          :for={{claim, i} <- Enum.with_index(@item.data[:claims] || [])}
          id={"#{@id}-claim-#{i}"}
          class="space-y-1 break-words"
        >
          <p class="font-medium">{claim.fact}</p>
          <p id={"#{@id}-claim-#{i}-has"} class="text-xs text-muted">
            Has: {proof_text(claim.proof)}
          </p>
          <p id={"#{@id}-claim-#{i}-wants"} class="text-xs text-muted">
            Policy wants: {proof_text(@item.data[:min_proof_level])}
          </p>
          <p id={"#{@id}-claim-#{i}-location"} class="text-xs text-muted">
            Points at
            <code class="select-all break-all font-mono text-base-content">{claim.location}</code>
          </p>
          <p
            :if={(claim.evidence || []) != []}
            id={"#{@id}-claim-#{i}-evidence"}
            class="flex flex-wrap items-center gap-1 text-xs text-muted"
          >
            Evidence
            <.tag :for={ref <- claim.evidence}>{ref}</.tag>
          </p>
        </li>
      </ul>
      <p data-role="proof-levels" class="text-xs text-muted">
        Proof levels, weakest first: {proof_legend()}.
      </p>
      <div class="space-y-1">
        <.button
          id={"#{@id}-files-toggle"}
          type="button"
          variant="ghost"
          size="sm"
          class="-ml-2"
          icon={if @files, do: "hero-chevron-down", else: "hero-chevron-right"}
          phx-click="toggle_changed_files"
          aria-expanded={to_string(@files != nil)}
          aria-controls={@files && "#{@id}-files"}
        >
          {if @files, do: "Hide files changed at the head", else: "Show files changed at the head"}
        </.button>
        <ul
          :if={@files}
          id={"#{@id}-files"}
          class="max-h-64 space-y-1 overflow-y-auto rounded border border-base-300 p-2"
        >
          <li :if={@files == []} class="text-xs text-muted">No changed files at the head.</li>
          <li
            :for={file <- @files}
            data-old-path={file["old_path"]}
            class="break-words font-mono text-xs"
          >
            <.path_text path={file["path"]} />
            <span :if={file["old_path"]} class="text-muted">
              (from <.path_text path={file["old_path"]} />)
            </span>
          </li>
        </ul>
      </div>
    </div>
    """
  end

  defp item_subject(%{item: %{kind: "spec_gap"}} = assigns) do
    ~H"""
    <p id={"#{item_dom_id(@item)}-subject"} class="break-words text-sm">
      {Enum.join(@item.subject, " › ")}
    </p>
    """
  end

  defp item_subject(%{item: %{kind: "diff_set_weakened"}} = assigns) do
    ~H"""
    <p id={"#{item_dom_id(@item)}-subject"} class="break-words text-sm">
      Diff set · scenario {@item.data[:id]}
      <span :if={@item.data[:change]} class="text-muted">
        · {@item.data[:change]}{if @item.data[:from_priority] != @item.data[:to_priority],
          do: " (#{@item.data[:from_priority] || "none"} → #{@item.data[:to_priority] || "none"})"}
      </span>
    </p>
    """
  end

  defp item_subject(%{item: %{kind: "size"}} = assigns) do
    ~H"""
    <p id={"#{item_dom_id(@item)}-subject"} class="font-mono text-xs text-muted">
      {@item.data[:changed_files]} files, {@item.data[:changed_lines]} lines · limits {@item.data[
        :max_changed_files
      ] || "none"} files, {@item.data[:max_changed_lines] || "none"} lines
    </p>
    """
  end

  defp item_subject(%{item: %{kind: "diff_only_set"}} = assigns) do
    rows = assigns.item.data[:scenarios] || []

    assigns =
      assign(assigns,
        id: item_dom_id(assigns.item),
        rows: rows,
        musts: Enum.count(rows, &(&1["priority"] == "must")),
        results:
          Map.new(~w(passed failed), &{&1, Enum.count(rows, fn r -> r["result"] == &1 end)})
      )

    ~H"""
    <div id={"#{@id}-subject"} class="space-y-1 text-sm">
      <p class="flex flex-wrap items-center gap-x-2 gap-y-1">
        <span>Diff set{if @item.data[:version], do: " v#{@item.data[:version]}"}</span>
        <.tag :if={@item.data[:digest]}>{short_sha(@item.data[:digest])}</.tag>
        <span id={"#{@id}-set-counts"} class="text-muted">
          {plural_count(length(@rows), "scenario", "scenarios")}, {@musts} Must
        </span>
      </p>
      <p
        :if={@item.data[:graded] == true}
        id={"#{@id}-set-results"}
        class="font-mono text-xs text-muted"
      >
        {@results["passed"]} passed · {@results["failed"]} failed · {length(@rows) -
          @results["passed"] - @results["failed"]} not run
      </p>
      <p :if={@item.data[:graded] != true} id={"#{@id}-not-graded"} class="text-xs text-muted">
        This set does not name the head, so no verification run counts for it yet.
      </p>
      <.link
        id={"#{@id}-set-link"}
        href="#qa-set-diff"
        class="inline-block text-xs underline decoration-base-300 underline-offset-2 hover:decoration-current"
      >
        Read the scenarios
      </.link>
    </div>
    """
  end

  defp item_subject(%{item: %{kind: "scenario_set_approval"}} = assigns) do
    ~H"""
    <p id={"#{item_dom_id(@item)}-subject"} class="text-sm">
      Intent set{if @item.data[:version], do: " v#{@item.data[:version]}"}
      <.tag :if={@item.data[:digest]}>{short_sha(@item.data[:digest])}</.tag>
    </p>
    """
  end

  defp item_subject(assigns), do: ~H""
end
