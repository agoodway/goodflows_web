defmodule GoodFlowsWeb.Api.V1.ReviewPolicyJSON do
  @moduledoc """
  Renders review policy versions. Every version carries the policy as
  written, the `effective` document, `active_settings`, and
  `builtin_ignore_paths`, the globs ignored on top of
  `effective.evidence.ignore_paths`, and `builtin_paths`, the `paths`
  entries applied after `effective.paths` unless it lists the same glob.
  Public keys
  (`redact?: true`) see `note` and `written_by` as null, and `policy` and
  `effective` without `orchestrator.user_id`. Version 0 has
  `written_by`, `note` and `inserted_at` null.

  Every response also carries a top-level `strict_authorization`:
  `available` when the server's producer binding
  (`GoodFlows.WorkflowRuns.Producer.strict_available?/0`) can authorize
  strict evidence, else `unavailable`, in which case `evidence.required_jobs`
  floors are advisory and a strict workflow never qualifies.
  """

  alias GoodFlows.Accounts.AccountUser
  alias GoodFlows.ReviewPolicies.{Document, Version}
  alias GoodFlows.WorkflowRuns.Producer

  @doc "Renders one version."
  def show(%{version: version, redact?: redact?}) do
    %{data: data(version, redact?), strict_authorization: strict_authorization()}
  end

  @doc "Renders one page of versions."
  def index(%{versions: versions, next_cursor: next_cursor, redact?: redact?}) do
    %{
      data: Enum.map(versions, &data(&1, redact?)),
      next_cursor: next_cursor,
      strict_authorization: strict_authorization()
    }
  end

  defp strict_authorization,
    do: if(Producer.strict_available?(), do: "available", else: "unavailable")

  defp data(%Version{} = version, redact?) do
    %{
      version: version.version,
      previous_version: version.previous_version,
      policy: document(version.document, redact?),
      effective: version.document |> Document.effective() |> document(redact?),
      note: if(redact?, do: nil, else: version.note),
      written_by: written_by(version, redact?),
      inserted_at: version.inserted_at && DateTime.to_iso8601(version.inserted_at),
      active_settings: Document.active_settings(),
      builtin_ignore_paths: Document.builtin_ignore_paths(),
      builtin_paths: Document.builtin_paths()
    }
  end

  defp document(%{"orchestrator" => section} = document, true),
    do: %{document | "orchestrator" => Map.delete(section, "user_id")}

  defp document(document, _redact?), do: document

  defp written_by(%Version{version: 0}, _redact?), do: nil
  defp written_by(%Version{}, true), do: nil
  defp written_by(%Version{account_user: %AccountUser{user_id: id}}, false), do: %{user_id: id}
  defp written_by(%Version{}, false), do: %{user_id: nil}
end
