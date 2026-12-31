defmodule GoodFlowsWeb.Plugs.BodyParsers do
  @moduledoc """
  The endpoint's `Plug.Parsers`, except for raw-body uploads
  (`raw_body_route?/1`).

  Test report uploads, `POST /api/v1/projects/:project/workflow-runs`, and
  the change request and review policy writes (`strict_json_route?/1`)
  are left unparsed (`body_params` stays `Plug.Conn.Unfetched`), so their
  body is not read before authentication and resource resolution.
  `GoodFlowsWeb.Plugs.TestReportBody` and
  `GoodFlowsWeb.Plugs.WorkflowRunBody` read them later with their own
  limits. `GET` on the workflow-run path is parsed normally, because list
  filters and cursors live in the query string.
  `GoodFlowsWeb.Plugs.RequireParsedBody` and
  `GoodFlowsWeb.SentryScrubber` use the same predicate.

  On an account's MCP endpoint only JSON is parsed. `GoodFlowsWeb.MCP.AuthPlug`
  refuses any other body, which may hold a presigned URL and so must not become
  request params, because those reach the debug log and Sentry. Every other
  request is parsed with the options given here, unchanged.
  """
  @behaviour Plug

  @impl Plug
  def init(opts) do
    {Plug.Parsers.init(opts), Plug.Parsers.init(Keyword.put(opts, :parsers, [:json]))}
  end

  @impl Plug
  def call(conn, {opts, json_only}) do
    cond do
      raw_body_route?(conn) -> conn
      mcp_route?(conn) -> Plug.Parsers.call(conn, json_only)
      true -> Plug.Parsers.call(conn, opts)
    end
  end

  defp mcp_route?(conn), do: match?(["accounts", _account, "mcp"], decoded_path(conn))

  @doc """
  Whether `conn` (or a path) addresses a route that reads its own raw body.

  The two forms differ for workflow runs. `POST
  /api/v1/projects/:project/workflow-runs` is raw: the body plug reads it
  after authentication. The path-list form returns false for that path.
  `SentryScrubber` and `RequireParsedBody` pass the conn, and a path match
  would skip `Plug.Parsers` on `GET`, leaving `query_params` unfetched and
  dropping list filters and cursors. Test report uploads match in both
  forms, on the path alone, as before.

  The conn's path segments are percent-decoded first, as `Phoenix.Router`
  decodes them to pick the route, so an encoded spelling such as
  `code%2Dreviews` is left unparsed too. Like the router, `URI.decode/1`
  leaves an invalid encoding as it is.
  """
  @spec raw_body_route?(Plug.Conn.t() | [String.t()]) :: boolean()
  def raw_body_route?(%Plug.Conn{} = conn) do
    conn = %{conn | path_info: decoded_path(conn)}

    workflow_run_upload?(conn) or strict_json_route?(conn) or
      test_report_upload?(conn.path_info)
  end

  def raw_body_route?(path_info) when is_list(path_info),
    do: test_report_upload?(path_info)

  @doc "The path segments of `conn`, percent-decoded as `Phoenix.Router` matches them."
  @spec decoded_path(Plug.Conn.t()) :: [String.t()]
  def decoded_path(%Plug.Conn{path_info: path_info}), do: Enum.map(path_info, &URI.decode/1)

  defp workflow_run_upload?(%Plug.Conn{
         method: "POST",
         path_info: ["api", "v1", "projects", _project, "workflow-runs"]
       }),
       do: true

  defp workflow_run_upload?(%Plug.Conn{}), do: false

  @doc """
  Whether `conn` is a change request or review policy write whose body
  `GoodFlowsWeb.Plugs.JsonBody` or `GoodFlowsWeb.Plugs.MarkdownBody` reads
  after authentication: creating a change request, reporting a merge, Git
  facts or claims, writing a review policy version, uploading, approving
  or rejecting a scenario set, uploading or committing a verify run,
  syncing a feature index, creating, pushing, moving, validating or editing the fields of a
  stored change or committing its pending push, uploading the specs snapshot, creating a release, starting or finishing a deployment, answering a review
  item, re-applying earlier review answers, setting a parent or dependencies, retargeting, acquiring a merge
  lease, joining a merge queue, asking or answering a builder's question,
  approving a merge, posting a code review, reporting a merge conflict resolution, recording a defect, creating, renaming or recoloring a tag, and registering a webhook (whose URL is a
  credential, so it never becomes request params). The state
  changes (`ready`, `draft`, `close`, `reopen`), marking a review task
  done, a merge lease heartbeat, publishing a release and rotating a webhook's signing secret
  take no body and are left unparsed
  too, so no body is read before authentication; whatever is sent is
  ignored.
  """
  @spec strict_json_route?(Plug.Conn.t()) :: boolean()
  def strict_json_route?(%Plug.Conn{
        method: "POST",
        path_info: ["api", "v1", "projects", _project, "change-requests"]
      }),
      do: true

  def strict_json_route?(%Plug.Conn{
        method: "POST",
        path_info: ["api", "v1", "projects", _project, "change-requests", _number, action]
      })
      when action in ~w(ready draft close reopen merged git-facts claims retarget merge-lease
                       merge-queue questions merge-approval code-reviews),
      do: true

  def strict_json_route?(%Plug.Conn{
        method: "POST",
        path_info: [
          "api",
          "v1",
          "projects",
          _project,
          "change-requests",
          _number,
          "questions",
          _question_id,
          "answer"
        ]
      }),
      do: true

  def strict_json_route?(%Plug.Conn{
        method: "PUT",
        path_info: ["api", "v1", "projects", _project, "change-requests", _number, edge]
      })
      when edge in ~w(parent dependencies),
      do: true

  def strict_json_route?(%Plug.Conn{
        method: "POST",
        path_info: ["api", "v1", "projects", _project, "merge-leases", _lease_id, "heartbeat"]
      }),
      do: true

  def strict_json_route?(%Plug.Conn{
        method: "PUT",
        path_info: ["api", "v1", "projects", _project, "merge-leases", _lease_id, "resolution"]
      }),
      do: true

  def strict_json_route?(%Plug.Conn{
        method: "PUT",
        path_info: ["api", "v1", "projects", _project, "review-policy"]
      }),
      do: true

  def strict_json_route?(%Plug.Conn{
        method: "PUT",
        path_info: ["api", "v1", "projects", _project, "specs"]
      }),
      do: true

  def strict_json_route?(%Plug.Conn{
        method: "POST",
        path_info: [
          "api",
          "v1",
          "projects",
          _project,
          "change-requests",
          _number,
          "scenario-sets"
        ]
      }),
      do: true

  def strict_json_route?(%Plug.Conn{
        method: "POST",
        path_info: [
          "api",
          "v1",
          "projects",
          _project,
          "change-requests",
          _number,
          "scenario-sets",
          _source,
          action
        ]
      })
      when action in ["approvals", "rejections"],
      do: true

  def strict_json_route?(%Plug.Conn{
        method: "POST",
        path_info: ["api", "v1", "projects", _project, resource]
      })
      when resource in [
             "verify-runs",
             "feature-index",
             "defects",
             "changes",
             "webhooks",
             "releases",
             "deployments",
             "tags"
           ],
      do: true

  def strict_json_route?(%Plug.Conn{
        method: "PATCH",
        path_info: ["api", "v1", "projects", _project, resource, _id]
      })
      when resource in ["tags", "changes"],
      do: true

  def strict_json_route?(%Plug.Conn{
        method: "POST",
        path_info: ["api", "v1", "projects", _project, "verify-runs", _run_id, "commit"]
      }),
      do: true

  def strict_json_route?(%Plug.Conn{
        method: "POST",
        path_info: ["api", "v1", "projects", _project, "webhooks", _id, "rotate_secret"]
      }),
      do: true

  def strict_json_route?(%Plug.Conn{
        method: "POST",
        path_info: ["api", "v1", "projects", _project, "releases", _version, "publish"]
      }),
      do: true

  def strict_json_route?(%Plug.Conn{
        method: "POST",
        path_info: ["api", "v1", "projects", _project, "deployments", _id, "status"]
      }),
      do: true

  def strict_json_route?(%Plug.Conn{
        method: "POST",
        path_info: ["api", "v1", "projects", _project, "changes", "pushes", _push_id, "commit"]
      }),
      do: true

  def strict_json_route?(%Plug.Conn{
        method: "POST",
        path_info: ["api", "v1", "projects", _project, "changes", "validate"]
      }),
      do: true

  def strict_json_route?(%Plug.Conn{
        method: "POST",
        path_info: ["api", "v1", "projects", _project, "changes", _change_id, action]
      })
      when action in ["versions", "state"],
      do: true

  def strict_json_route?(%Plug.Conn{
        method: "POST",
        path_info: [
          "api",
          "v1",
          "projects",
          _project,
          "change-requests",
          _number,
          "review",
          "items",
          _item_id,
          "answers"
        ]
      }),
      do: true

  def strict_json_route?(%Plug.Conn{
        method: "POST",
        path_info: [
          "api",
          "v1",
          "projects",
          _project,
          "change-requests",
          _number,
          "review",
          "reapply"
        ]
      }),
      do: true

  def strict_json_route?(%Plug.Conn{
        method: "POST",
        path_info: [
          "api",
          "v1",
          "projects",
          _project,
          "change-requests",
          _number,
          "tasks",
          _task_id,
          "done"
        ]
      }),
      do: true

  def strict_json_route?(%Plug.Conn{}), do: false

  @doc "Whether `conn` (or a path) addresses the test report upload route."
  @spec test_report_upload?(Plug.Conn.t() | [String.t()]) :: boolean()
  def test_report_upload?(%Plug.Conn{path_info: path_info}), do: test_report_upload?(path_info)
  def test_report_upload?(["api", "v1", "projects", _project, "test-reports"]), do: true
  def test_report_upload?(_path_info), do: false
end
