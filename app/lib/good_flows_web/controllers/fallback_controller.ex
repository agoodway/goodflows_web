defmodule GoodFlowsWeb.FallbackController do
  @moduledoc """
  `action_fallback` for API controllers: turns `{:error, _}` results into
  JSON error responses.
  """
  use GoodFlowsWeb, :controller

  alias GoodFlows.CodeReviews
  alias GoodFlows.OrchestratorDecisions
  alias GoodFlows.ReviewPolicies.Orchestrator
  alias GoodFlows.StoredChanges.Change
  alias GoodFlowsWeb.{ChangesetJSON, ErrorJSON}
  alias Plug.Conn.Status

  @doc "Renders the error response for a controller action's `{:error, _}` result."
  def call(conn, {:error, %Ecto.Changeset{} = changeset}) do
    conn
    |> put_status(:unprocessable_entity)
    |> put_view(json: ChangesetJSON)
    |> render(:error, changeset: changeset)
  end

  def call(conn, {:error, :active_run}) do
    conn
    |> put_status(:conflict)
    |> json(%{errors: %{detail: "The recipe has a queued or running run"}})
  end

  def call(conn, {:error, :has_recipes}) do
    conn
    |> put_status(:conflict)
    |> json(%{errors: %{detail: "The project still has recipes; delete them first"}})
  end

  def call(conn, {:error, :has_test_reports}) do
    conn
    |> put_status(:conflict)
    |> json(%{errors: %{detail: "The project has stored test reports and cannot be deleted"}})
  end

  def call(conn, {:error, :has_workflow_runs}) do
    conn
    |> put_status(:conflict)
    |> json(%{errors: %{detail: "The project has stored workflow runs and cannot be deleted"}})
  end

  def call(conn, {:error, :has_change_requests}) do
    conn
    |> put_status(:conflict)
    |> json(%{errors: %{detail: "The project has change requests and cannot be deleted"}})
  end

  def call(conn, {:error, :has_verify_runs}) do
    conn
    |> put_status(:conflict)
    |> json(%{errors: %{detail: "The project has verification runs and cannot be deleted"}})
  end

  def call(conn, {:error, :has_stored_changes}) do
    conn
    |> put_status(:conflict)
    |> json(%{
      errors: %{
        detail:
          "The project has stored changes and cannot be deleted; delete them first. A stored " <>
            "change with an archived version cannot be deleted: it is kept for the archive " <>
            "summary that points at it, so a project with one stays"
      }
    })
  end

  def call(conn, {:error, :has_releases}) do
    conn
    |> put_status(:conflict)
    |> json(%{
      errors: %{
        detail:
          "The project has releases and cannot be deleted; delete them first. A release " <>
            "that a deployment names cannot be deleted: deployments are kept as history, " <>
            "so a project with deployments stays"
      }
    })
  end

  def call(conn, {:error, :has_deployments}) do
    conn
    |> put_status(:conflict)
    |> json(%{
      errors: %{
        detail:
          "The project has deployments and cannot be deleted; deployments are kept as " <>
            "history and cannot be removed, so the project stays"
      }
    })
  end

  def call(conn, {:error, {:deployment_finished, status}}) do
    conn
    |> put_status(:conflict)
    |> json(%{
      errors: %{
        detail:
          "The deployment already finished with status #{status}, which cannot change; " <>
            "start a new deployment to record another outcome"
      }
    })
  end

  def call(conn, {:error, {:external_id_conflict, deployment_id, fields}}) do
    conflict(conn, %{
      error: "external_id_conflict",
      deployment_id: deployment_id,
      fields: fields,
      detail:
        "Deployment #{deployment_id} already has this external_id with a different " <>
          "#{Enum.join(fields, ", ")}; send its stored values again, or start a new " <>
          "deployment with a new external_id"
    })
  end

  def call(conn, {:error, :deployment_storage_unavailable}) do
    conn
    |> put_status(:service_unavailable)
    |> put_resp_header("retry-after", "1")
    |> json(%{
      errors: %{
        detail:
          "The database did not answer in time, so the deployment may or may not be " <>
            "stored; send the same body again, which never stores a second one"
      }
    })
  end

  def call(conn, {:error, :release_conflict}) do
    conn
    |> put_status(:conflict)
    |> json(%{
      errors: %{
        detail:
          "A release with a different commit, notes or files is already stored under this " <>
            "version; send the stored body again, or use a new version"
      }
    })
  end

  def call(conn, {:error, :release_deployed}) do
    conn
    |> put_status(:conflict)
    |> json(%{
      errors: %{
        detail:
          "Deployments name this release, so it cannot be deleted; deployments are kept as " <>
            "history, so the release stays. Publish a new version instead"
      }
    })
  end

  def call(conn, {:error, {:project_archived, slug}}) do
    conflict(conn, %{
      error: "project_archived",
      detail:
        "Project #{slug} is archived, so it takes no writes. An owner or admin of the " <>
          "account must unarchive it first (POST /api/v1/projects/#{slug}/unarchive)."
    })
  end

  def call(conn, {:error, {:stored_change_archived, change_id}}) do
    conn
    |> put_status(:conflict)
    |> json(%{
      errors: %{
        error: "change_archived",
        detail: "#{change_id} is archived and takes no further pushes; give a new change a new id"
      }
    })
  end

  def call(conn, {:error, {:change_locked, state}}) do
    conflict(conn, %{
      error: "change_locked",
      state: state,
      detail: "The change is #{state} and takes no ordinary push; " <> locked_detail(state)
    })
  end

  def call(conn, {:error, {:archive_not_allowed, state}}) do
    conflict(conn, %{
      error: "archive_not_allowed",
      state: state,
      detail:
        "An archive push is accepted only while the change is in_progress, in_review, or " <>
          "done while its latest version is not archived; this change is #{state}, so " <>
          archive_refused_detail(state)
    })
  end

  def call(conn, {:error, {:version_conflict, latest}}) do
    {number, content} =
      case latest do
        nil ->
          {0, %{files: [], artifacts: []}}

        n when is_integer(n) ->
          {n, %{}}

        version ->
          {version.version,
           %{
             type: Change.type(version),
             files: version_files(version),
             artifacts: version_artifacts(version)
           }}
      end

    conflict(
      conn,
      Map.merge(content, %{
        error: "version_conflict",
        latest_version: number,
        detail: version_conflict_detail(latest, number)
      })
    )
  end

  def call(conn, {:error, {:change_invalid, validation}}) do
    conflict(conn, %{
      error: "change_invalid",
      detail:
        "The change's latest version does not validate against the project's specs; fix " <>
          "the errors listed in validation.errors (#{validation["errors_total"]} in all), " <>
          "push the change, and try again",
      validation: validation
    })
  end

  def call(conn, {:error, :validation_unfinished}) do
    conn
    |> put_status(:service_unavailable)
    |> put_resp_header("retry-after", "1")
    |> json(%{
      errors: %{
        detail:
          "Validating the change could not finish; nothing was changed, so retry the request"
      }
    })
  end

  def call(conn, {:error, {:change_exists, change}}) do
    conflict(conn, %{
      error: "change_exists",
      state: change.state,
      title: change.title,
      detail:
        "The project already has a change #{change.change_id}; push to it, or create the " <>
          "new change with another id"
    })
  end

  def call(conn, {:error, {:tag_exists, tag}}) do
    conflict(conn, %{
      error: "tag_exists",
      name: tag.name,
      color: tag.color,
      detail:
        "The project already has a tag with this name, ignoring case; use that tag, or " <>
          "choose another name"
    })
  end

  def call(conn, {:error, :tag_limit}) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(%{
      errors: %{
        error: "tag_limit",
        detail:
          "The project already holds #{GoodFlows.ChangeTags.max_tags()} tags, the most it " <>
            "may hold; delete a tag it no longer needs, then create this one"
      }
    })
  end

  def call(conn, {:error, :unknown_assignee}) do
    unprocessable(conn, %{
      error: "unknown_assignee",
      detail:
        "assignee is not the email of a member of this account; give a member's email, or " <>
          "null to unassign the change"
    })
  end

  def call(conn, {:error, {:unknown_tag, names}}) do
    unprocessable(conn, %{
      error: "unknown_tag",
      names: names,
      detail:
        "The project has no tag named #{Enum.join(names, ", ")}; create the tag first, or " <>
          "fix the name"
    })
  end

  def call(conn, {:error, :unknown_neighbor}) do
    unprocessable(conn, %{
      error: "unknown_neighbor",
      detail:
        "rank must name another change of this project to place this one next to; list the " <>
          "changes with sort=rank to find one"
    })
  end

  def call(conn, {:error, {:transition_not_allowed, from, to}}) do
    conflict(conn, %{
      error: "transition_not_allowed",
      from: from,
      to: to,
      detail: transition_detail(from, to)
    })
  end

  def call(conn, {:error, {:state_derived, from, to}}) do
    conflict(conn, %{
      error: "state_derived",
      from: from,
      to: to,
      detail:
        "No one moves a change from #{from} to #{to} by hand; in_review and done follow the " <>
          "change's change requests, so open, ready or merge a change request instead"
    })
  end

  def call(conn, {:error, {:change_request_active, change_requests}}) do
    numbers = Enum.map_join(change_requests, ", ", &"##{&1.number} (#{&1.state})")

    conflict(conn, %{
      error: "change_request_active",
      change_requests: change_requests,
      detail:
        "Change requests #{numbers} still work on this change; close them, then abandon " <>
          "the change"
    })
  end

  def call(conn, {:error, :approver_forbidden}) do
    conn
    |> put_status(:forbidden)
    |> json(%{
      errors: %{
        error: "approver_forbidden",
        detail:
          "The project's scenarios.approver does not let this key's member approve this " <>
            "version; ask a member it allows to move the change to ready_for_agent"
      }
    })
  end

  def call(conn, {:error, {:orchestrator_forbidden, reason}}) do
    conn
    |> put_status(:forbidden)
    |> json(%{errors: %{error: "orchestrator_forbidden", detail: Orchestrator.refusal(reason)}})
  end

  def call(conn, {:error, :not_orchestrator}) do
    conn
    |> put_status(:forbidden)
    |> json(%{
      errors: %{
        error: "not_orchestrator",
        detail:
          "Only the member the review policy names in orchestrator.user_id may approve a " <>
            "merge here, and this key's member is not that member; ask the orchestrator to " <>
            "approve it, or an owner or admin to name this member in the policy"
      }
    })
  end

  def call(conn, {:error, {:merge_approval_lapsed, author}}) do
    conflict(conn, %{error: "merge_approval_lapsed", detail: merge_approval_lapsed_detail(author)})
  end

  def call(conn, {:error, {:decisions_closed, state}}) do
    conn
    |> put_status(:conflict)
    |> json(%{errors: %{detail: decisions_closed_detail(state)}})
  end

  def call(conn, {:error, :already_answered}) do
    conflict(conn, %{
      error: "already_answered",
      detail:
        "The question already has another answer, and the first answer stands; read it with " <>
          "GET /api/v1/projects/:project/change-requests/:number/questions"
    })
  end

  def call(conn, {:error, :too_many_questions}) do
    conflict(conn, %{
      error: "too_many_questions",
      detail:
        "The change request already holds #{OrchestratorDecisions.max_questions()} questions, " <>
          "the most it may hold, and questions are never removed; ask the rest where a " <>
          "person reads them, such as the builder's thread"
    })
  end

  def call(conn, {:error, :review_id_conflict}) do
    conflict(conn, %{
      error: "review_id_conflict",
      detail:
        "The change request already has a different review under this review_id, and a " <>
          "stored review never changes; post this one with a new review_id"
    })
  end

  def call(conn, {:error, {:change_request_not_active, state}}) do
    conflict(conn, %{
      error: "change_request_not_active",
      detail: code_review_refused_detail(state)
    })
  end

  def call(conn, {:error, :code_review_limit}) do
    conflict(conn, %{
      error: "code_review_limit",
      detail:
        "The change request already holds #{CodeReviews.max_reviews()} code reviews, the " <>
          "most it may hold, and reviews are never removed; keep this one outside GoodFlows, " <>
          "or open a new change request for the remaining work"
    })
  end

  def call(conn, {:error, {:uploads_missing, paths}}) do
    conn
    |> put_status(:conflict)
    |> json(%{
      errors: %{
        error: "uploads_missing",
        detail:
          "These artifacts are not in the object store with their declared size and " <>
            "SHA-256: #{Enum.join(paths, ", ")}; upload them, or send the push again for " <>
            "fresh upload URLs, then commit again",
        paths: paths
      }
    })
  end

  def call(conn, {:error, {:artifact_size_mismatch, %{sha256: sha256, size: size, path: path}}}) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(%{
      errors: %{
        error: "artifact_size_mismatch",
        detail:
          "#{path} declares sha256 #{sha256}, which this project stores with size #{size}; " <>
            "declare the file's real size",
        sha256: sha256,
        size: size
      }
    })
  end

  def call(conn, {:error, {:artifact_quota_exceeded, cap}}) do
    conn
    |> put_status(507)
    |> json(%{
      errors: %{
        detail:
          "The push's new artifacts would bring the project's artifact storage over its cap " <>
            "of #{cap} bytes; delete stored changes the project no longer needs, or push " <>
            "smaller artifacts"
      }
    })
  end

  def call(conn, {:error, {:stored_change_linked, change_requests}}) do
    numbers = Enum.map_join(change_requests, ", ", &"##{&1.number} (#{&1.state})")

    conn
    |> put_status(:conflict)
    |> json(%{
      errors: %{
        detail:
          "Change requests #{numbers} link this change, so it cannot be deleted while they exist",
        change_requests: change_requests
      }
    })
  end

  def call(conn, {:error, {:stored_change_archived_delete, change_id, version}}) do
    conflict(conn, %{
      error: "change_archived",
      archived_version: version,
      detail:
        "#{change_id} has archived version #{version}, and an archived change cannot be " <>
          "deleted; an archive summary in a repository may point at that version. The " <>
          "change is kept, so start new work under a new change id"
    })
  end

  def call(conn, {:error, :stale_digest}) do
    conn
    |> put_status(:conflict)
    |> json(%{errors: %{detail: "digest is not the current intent scenario set's digest"}})
  end

  def call(conn, {:error, :verify_run_conflict}) do
    conn
    |> put_status(:conflict)
    |> json(%{
      errors: %{detail: "A different verification run is already stored under this run id"}
    })
  end

  def call(conn, {:error, :artifact_too_large}) do
    conn
    |> put_status(413)
    |> json(%{errors: %{detail: "An artifact is larger than 50 MB"}})
  end

  def call(conn, {:error, :object_store_unconfigured}) do
    conn
    |> put_status(:service_unavailable)
    |> json(%{errors: %{detail: "Artifacts need object storage, which is not configured"}})
  end

  def call(conn, {:error, {:object_store_unconfigured, detail}}) when is_binary(detail) do
    conn
    |> put_status(:service_unavailable)
    |> json(%{errors: %{detail: detail}})
  end

  def call(conn, {:error, {:invalid_body, errors}}) when is_map(errors) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(%{errors: errors})
  end

  def call(conn, {:error, {:stale_head, head}}) do
    conn
    |> put_status(:conflict)
    |> json(%{errors: %{detail: "head is not the change request's current head", head: head}})
  end

  def call(conn, {:error, {:coded_conflict, error, extra}}) when is_map(extra) do
    detail =
      cond do
        conn.private[:phoenix_controller] == GoodFlowsWeb.Api.V1.MergeLeaseController and
            action_name(conn) == :resolution ->
          resolution_conflict_detail(error)

        conn.private[:phoenix_controller] == GoodFlowsWeb.Api.V1.MergeQueueController and
            action_name(conn) == :join ->
          join_conflict_detail(error)

        is_map_key(extra, :next_change_request) ->
          line_conflict_detail(extra)

        # Only an acquire that kept losing races with a changing slot
        # answers slot_taken with neither a holder nor a line.
        error == "slot_taken" and extra == %{} ->
          "The merge slot changed while the lease was being acquired; acquire again, " <>
            "or join the merge line with POST " <>
            "/api/v1/projects/:project/change-requests/:number/merge-queue"

        true ->
          conflict_detail(error)
      end

    conn
    |> put_status(:conflict)
    |> json(%{errors: Map.merge(%{detail: detail, error: error}, extra)})
  end

  def call(conn, {:error, {:change_not_found, change_id}}) do
    conn
    |> put_status(:not_found)
    |> json(%{
      errors: %{
        error: "change_not_found",
        detail:
          "The project has no stored change #{change_id}; create it with POST /changes, push " <>
            "it and move it to ready_for_agent, then open the change request"
      }
    })
  end

  def call(conn, {:error, {:change_done, change_id}}) do
    conflict(conn, %{
      error: "change_done",
      detail:
        "#{change_id} is done, which is final, so it takes no new change request; create a " <>
          "new change with a new id for further work"
    })
  end

  def call(conn, {:error, {:change_not_approved, change_id, state}}) do
    conflict(conn, %{
      error: "change_not_approved",
      state: state,
      detail:
        "#{change_id} is #{state}, so no one approved it; move it to ready_for_agent with " <>
          "the version you approve, then try again"
    })
  end

  def call(conn, {:error, :invalid_transition}) do
    conn
    |> put_status(:conflict)
    |> json(%{errors: %{detail: "The change request's state does not allow this"}})
  end

  def call(conn, {:error, :not_active}) do
    conn
    |> put_status(:conflict)
    |> json(%{errors: %{detail: "Only draft and open change requests accept reports"}})
  end

  def call(conn, {:error, :merge_conflict}) do
    conn
    |> put_status(:conflict)
    |> json(%{errors: %{detail: "The change request was merged with another commit or branch"}})
  end

  def call(conn, {:error, :git_facts_conflict}) do
    conn
    |> put_status(:conflict)
    |> json(%{
      errors: %{
        detail:
          "Different Git facts are stored for this head and target, and a stored report " <>
            "cannot change: report a new head, or send the stored document again"
      }
    })
  end

  def call(conn, {:error, :claims_conflict}) do
    conn
    |> put_status(:conflict)
    |> json(%{errors: %{detail: "Different claims are stored for this head"}})
  end

  def call(conn, {:error, :policy_version_conflict}) do
    conn
    |> put_status(:conflict)
    |> json(%{errors: %{detail: "previous_version is not the current policy version"}})
  end

  def call(conn, {:error, {:invalid_test_report, errors}}) when is_map(errors) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(%{errors: errors})
  end

  def call(conn, {:error, :test_report_conflict}) do
    conn
    |> put_status(:conflict)
    |> json(%{
      errors: %{
        detail: "A different test report is already stored under this report identity"
      }
    })
  end

  def call(conn, {:error, :test_report_storage_unavailable}) do
    conn
    |> put_status(:service_unavailable)
    |> put_resp_header("retry-after", "1")
    |> json(%{errors: %{detail: "The test report could not be stored; retry the same request"}})
  end

  def call(conn, {:error, :run_tests_unavailable}) do
    conn
    |> put_status(:service_unavailable)
    |> put_resp_header("retry-after", "1")
    |> json(%{
      errors: %{
        detail:
          "Too many reads of tests are running, or the database did not answer in time; " <>
            "send the request again, and name a job to read fewer reports if it keeps failing"
      }
    })
  end

  def call(conn, {:error, :ci_health_busy}) do
    conn
    |> put_status(:service_unavailable)
    |> put_resp_header("retry-after", "1")
    |> json(%{
      errors: %{
        detail:
          "Another read of CI health is running: one read runs at a time for an account, and " <>
            "two on a server. Send the request again once it is done"
      }
    })
  end

  def call(conn, {:error, :ci_health_unavailable}) do
    conn
    |> put_status(:service_unavailable)
    |> put_resp_header("retry-after", "1")
    |> json(%{
      errors: %{
        detail:
          "The database did not answer the read of CI health in time; send the request again, " <>
            "and ask for fewer days, one environment or one branch if it keeps failing"
      }
    })
  end

  def call(conn, {:error, :ci_health_too_large}) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(%{
      errors: %{
        limit: [
          "gives an answer of more than 4 MiB; send a lower limit, name one environment or ask " <>
            "for fewer days"
        ]
      }
    })
  end

  def call(conn, {:error, {:invalid_workflow_run, errors}}) when is_map(errors) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(%{errors: errors})
  end

  def call(conn, {:error, :workflow_run_conflict}) do
    conn
    |> put_status(:conflict)
    |> json(%{
      errors: %{
        detail: "A different workflow run is already stored under this run identity"
      }
    })
  end

  def call(conn, {:error, :workflow_run_storage_unavailable}) do
    conn
    |> put_status(:service_unavailable)
    |> put_resp_header("retry-after", "1")
    |> json(%{
      errors: %{detail: "The workflow run could not be stored; retry the same request"}
    })
  end

  def call(conn, {:error, {:conflict, active_run_id}}) when is_binary(active_run_id) do
    conn
    |> put_status(:conflict)
    |> json(%{
      errors: %{
        detail: "A run is already queued or running for this sprite",
        active_run_id: active_run_id
      }
    })
  end

  def call(conn, {:error, {:unprocessable, detail}}) when is_binary(detail) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(%{errors: %{detail: detail}})
  end

  def call(conn, {:error, {status, detail}})
      when status in [:not_found, :forbidden] and is_binary(detail) do
    conn
    |> put_status(status)
    |> json(%{errors: %{detail: detail}})
  end

  def call(conn, {:error, :admission_contended}) do
    conn
    |> put_status(:service_unavailable)
    |> put_resp_header("retry-after", "1")
    |> json(%{
      errors: %{
        detail: "Runs for this sprite were starting and finishing concurrently; retry the request"
      }
    })
  end

  def call(conn, {:error, {:enqueue_failed, _reason}}) do
    conn
    |> put_status(:service_unavailable)
    |> json(%{errors: %{detail: "The run could not be queued; no run was created"}})
  end

  def call(conn, {:error, :cache_conflict}) do
    conn
    |> put_status(:conflict)
    |> json(%{errors: %{detail: "The key is already committed or reserved in this scope"}})
  end

  def call(conn, {:error, :entry_too_large}) do
    conn
    |> put_status(413)
    |> json(%{errors: %{detail: "size is above the cache entry cap"}})
  end

  def call(conn, {:error, :quota_exceeded}) do
    conn
    |> put_status(507)
    |> json(%{
      errors: %{detail: "Unexpired reservations fill the project's cache quota; retry later"}
    })
  end

  def call(conn, {:error, :unsupported_media_type}) do
    conn
    |> put_status(:unsupported_media_type)
    |> json(ErrorJSON.render("415.json", %{}))
  end

  def call(conn, {:error, :object_store_unavailable}) do
    conn
    |> put_status(:service_unavailable)
    |> put_resp_header("retry-after", "1")
    |> json(%{errors: %{detail: "The cache object store is unavailable; retry the request"}})
  end

  def call(conn, {:error, status}) when status in [:not_found, :forbidden, :unauthorized] do
    conn
    |> put_status(status)
    |> json(ErrorJSON.render("#{Status.code(status)}.json", %{}))
  end

  @doc "Why a change request in this state takes no question, answer or merge approval."
  @spec decisions_closed_detail(String.t()) :: String.t()
  def decisions_closed_detail("closed"),
    do:
      "The change request is closed, so it takes no question, answer or merge approval; " <>
        "reopen it first"

  def decisions_closed_detail("merged"),
    do:
      "The change request is merged, which is final, so it takes no question, answer or " <>
        "merge approval; open a new change request for further work"

  @doc """
  Why the orchestrator cannot take over a stored merge approval by
  `author` that no longer counts, and what the builder needs instead.
  """
  @spec merge_approval_lapsed_detail(String.t()) :: String.t()
  def merge_approval_lapsed_detail(author),
    do:
      "The change request already has a merge approval by #{author}, which no longer counts " <>
        "under the current review policy and stays theirs; a person's merge approval is " <>
        "needed before merging"

  defp code_review_refused_detail("closed"),
    do: "The change request is closed, so it takes no new code review; reopen it first"

  defp code_review_refused_detail("merged"),
    do:
      "The change request is merged, which is final, so it takes no new code review; post " <>
        "the review on the change request of the follow-up work"

  defp conflict_detail("not_open"), do: "The change request is not open"
  defp conflict_detail("stale_head"), do: "head is not the change request's current head"
  defp conflict_detail("not_mergeable"), do: "The change request's verdict is not mergeable"

  defp conflict_detail("slot_taken"),
    do:
      "Another lease holds the merge slot; join the merge line with POST " <>
        "/api/v1/projects/:project/change-requests/:number/merge-queue and acquire once " <>
        "merge_queue_ready names your entry"

  defp conflict_detail("lease_not_active"), do: "The lease is unknown, released or expired"
  defp conflict_detail("not_editable"), do: "Only draft and open change requests can change"
  defp conflict_detail("parent_not_merged"), do: "The parent change request is not merged"
  defp conflict_detail("lease_held"), do: "The change request holds a merge lease"

  defp conflict_detail("stale_queue_entry"),
    do:
      "queue_entry names no current turn of this change request, so no lease was granted; " <>
        "read its merge queue entry and acquire with the current entry_id once it is ready"

  defp conflict_detail("target_changed"),
    do:
      "target_branch is not the change request's target branch; join with its current " <>
        "target branch"

  defp conflict_detail("already_leased"),
    do: "The change request holds the merge lease; merge, or release the lease, instead"

  defp conflict_detail("needs_review"),
    do:
      "The change request's verdict needs review, so the lease was released. " <>
        "Get its review items answered, then acquire the lease again"

  defp join_conflict_detail("not_open"),
    do: "The change request is not open; reopen it or mark it ready, then join"

  defp join_conflict_detail("stale_head"),
    do:
      "head is not the change request's current head; report the current head, " <>
        "then join with it"

  defp join_conflict_detail("not_mergeable"),
    do:
      "The change request's verdict is not mergeable; fix the reasons its verdict lists, " <>
        "then join"

  defp join_conflict_detail(error), do: conflict_detail(error)

  # A caller in line has joined already and waits for its turn; one not
  # in line joins first.
  defp line_conflict_detail(%{next_change_request: next, position: position}),
    do:
      "Change request #{next} has the next turn in the merge line; your entry is at " <>
        "position #{position}, so wait for merge_queue_ready naming your entry and " <>
        "acquire then"

  defp line_conflict_detail(%{next_change_request: next}),
    do:
      "Change request #{next} has the next turn in the merge line; join the line with " <>
        "POST /api/v1/projects/:project/change-requests/:number/merge-queue and acquire " <>
        "once your entry is ready"

  defp resolution_conflict_detail("stale_head"),
    do:
      "The lease was acquired at an older head; acquire a lease at the current head, " <>
        "then report the resolution again"

  defp resolution_conflict_detail("lease_not_active"),
    do:
      "The lease is unknown, released or expired; acquire a new lease, merge again " <>
        "and report the resolution under it"

  defp resolution_conflict_detail(error), do: conflict_detail(error)

  defp conflict(conn, errors),
    do: conn |> put_status(:conflict) |> json(%{errors: errors})

  defp unprocessable(conn, errors),
    do: conn |> put_status(:unprocessable_entity) |> json(%{errors: errors})

  @doc "Why a change in state `from` cannot be moved to `to`, and what to do instead."
  @spec transition_detail(String.t(), String.t()) :: String.t()
  def transition_detail("done", to),
    do:
      "The change is done, which is final, so no one moves it to #{to}; create a new " <>
        "change with a new id for further work"

  def transition_detail(from, "in_progress"),
    do:
      "A change starts only from ready_for_agent, and this one is #{from}; approve it by " <>
        "moving it to ready_for_agent, then start it"

  def transition_detail(from, to) when from in ~w(in_progress in_review),
    do:
      "A change in #{from} moves to #{to} only through its change requests; it can only be " <>
        "abandoned by hand once none of them is draft or open"

  def transition_detail("ready_for_agent", "ready_for_agent"),
    do:
      "The change is already in ready_for_agent and stands approved at its " <>
        "approved_version; move it back to ready_for_human, then move it to " <>
        "ready_for_agent naming the version to approve"

  def transition_detail("backlog", "ready_for_human"),
    do: "A change with no version cannot move to ready_for_human; push its files first"

  def transition_detail("abandoned", to),
    do:
      "An abandoned change cannot move to #{to}; restore it to backlog first, then move it " <>
        "from there"

  def transition_detail(from, to),
    do:
      "A change cannot move from #{from} to #{to}; read its state and move it only to a " <>
        "state its current one allows"

  defp locked_detail("abandoned"), do: "restore it to backlog first, then push"

  defp locked_detail("done"),
    do: "the change is finished, so create a new change with a new id for further work"

  defp locked_detail(_in_build),
    do:
      "only the build's archive push is accepted, and the state follows the change's " <>
        "change requests"

  defp archive_refused_detail("abandoned"), do: locked_detail("abandoned")
  defp archive_refused_detail(_before_build), do: "push without archive"

  @doc """
  Why the version a move or push named is refused, given the change's latest
  one: its number for a move, the version (or nil) for a push.
  """
  @spec version_conflict_detail(non_neg_integer() | struct() | nil, non_neg_integer()) ::
          String.t()
  # A move answers with the latest number only; a push with the version.
  # Reached only from backlog (to abandoned or ready_for_agent) and from
  # abandoned (to backlog): leaving version out works for the first and
  # last, and approving needs a pushed version, which backlog accepts.
  def version_conflict_detail(0, _number),
    do:
      "The change has no version yet; leave version out, or, to approve it, push its " <>
        "files to it in backlog first"

  def version_conflict_detail(latest, number) when is_integer(latest),
    do:
      "The version named or validated is not the latest or was replaced; review version " <>
        "#{number}, then move the change again naming version #{number}"

  def version_conflict_detail(_latest, number),
    do:
      "The latest version is #{number}, not the one named; read version #{number}, " <>
        "merge your edit into it and send it again with #{number}"

  defp version_files(version),
    do: version.files |> Enum.sort() |> Enum.map(fn {path, text} -> %{path: path, text: text} end)

  defp version_artifacts(version) do
    version.artifacts
    |> Enum.sort_by(& &1.path)
    |> Enum.map(fn artifact ->
      %{
        path: artifact.path,
        size: artifact.object.size,
        content_type: artifact.object.content_type,
        sha256: artifact.object.sha256
      }
    end)
  end
end
