defmodule GoodFlowsWeb.Api.V1.ScenarioSetJSON do
  @moduledoc """
  Renders scenario set versions, decisions and comparisons.

  Public keys (`redact?: true`) see `content`, `front_matter` and
  `sections` as null; `source`, `version`, `digest`, `inserted_at`,
  `approved`, `accepted` and each scenario's `id` and `priority`
  (`scenarios`) are as stored. Decisions show `note` and `decided_by.user_id` as null;
  a decision's `change` (`{id, version, added}` for a change approval,
  else null) is as stored for every key, with `added` `[]` on a change
  approval stored before it had one.

  An upload's response carries `change_approval` only when its body had
  `approval`; `added` is in it only when `recorded` is true.

  `approved`, and `accepted` on intent versions, are left out when the
  project's policy has `scenarios.require_approved_intent` false
  (`approval?: false`).
  """

  alias GoodFlows.Accounts.AccountUser
  alias GoodFlows.ScenarioSets.{Decision, Version}

  @doc "Renders one version, with its decisions when given."
  def show(
        %{version: version, approved: approved, accepted: accepted, redact?: redact?} = assigns
      ) do
    data =
      version
      |> version(approved, accepted, redact?)
      |> drop_approval(version.source, assigns.approval?)
      |> put_present(
        :decisions,
        assigns[:decisions] && Enum.map(assigns.decisions, &decision(&1, redact?))
      )
      |> put_present(:duplicate, assigns[:duplicate])
      |> put_present(:change_approval, assigns[:change_approval])

    %{data: data}
  end

  @doc "Renders the intent and diff sets of a change request."
  def index(%{sets: sets, approval?: approval?, redact?: redact?}) do
    data =
      Map.new(sets, fn {source, listed} ->
        current =
          case listed do
            [%{version: v, approved: a, accepted: accepted} | _rest] ->
              v |> version(a, accepted, redact?) |> drop_approval(source, approval?)

            [] ->
              nil
          end

        {source,
         %{
           current: current,
           versions:
             Enum.map(listed, fn %{version: v, approved: a, accepted: accepted} ->
               %{
                 version: v.version,
                 digest: v.digest,
                 inserted_at: DateTime.to_iso8601(v.inserted_at),
                 approved: a,
                 accepted: accepted
               }
               |> drop_approval(source, approval?)
             end)
         }}
      end)

    %{data: data}
  end

  @doc "Renders one decision."
  def decision(%{decision: decision, redact?: redact?}), do: %{data: decision(decision, redact?)}

  @doc "Renders a comparison."
  def compare(%{source: source, comparison: comparison}) do
    %{
      data: %{
        source: source,
        from: comparison.from && comparison.from.version,
        to: comparison.to.version,
        changes: comparison.changes
      }
    }
  end

  defp version(%Version{} = version, approved, accepted, redact?) do
    %{
      source: version.source,
      version: version.version,
      digest: version.digest,
      approved: approved,
      accepted: accepted,
      inserted_at: DateTime.to_iso8601(version.inserted_at),
      scenarios: Version.scenarios(version),
      content: if(redact?, do: nil, else: version.content),
      front_matter: if(redact?, do: nil, else: version.front_matter),
      sections: if(redact?, do: nil, else: version.sections)
    }
  end

  defp decision(%Decision{} = decision, redact?) do
    %{
      decision: decision.decision,
      digest: decision.digest,
      note: if(redact?, do: nil, else: decision.note),
      decided_by: %{user_id: user_id(decision.account_user, redact?)},
      decided_at: DateTime.to_iso8601(decision.inserted_at),
      channel: decision.channel,
      change: change(decision)
    }
  end

  defp change(%Decision{change_id: nil}), do: nil

  defp change(%Decision{change_id: id, change_version: version} = decision),
    do: %{id: id, version: version, added: Decision.added(decision)}

  defp user_id(%AccountUser{user_id: id}, false), do: id
  defp user_id(_account_user, _redact?), do: nil

  defp drop_approval(map, _source, true), do: map
  defp drop_approval(map, "intent", false), do: Map.drop(map, [:approved, :accepted])
  defp drop_approval(map, _source, false), do: Map.delete(map, :approved)

  defp put_present(map, _key, nil), do: map
  defp put_present(map, key, value), do: Map.put(map, key, value)
end
