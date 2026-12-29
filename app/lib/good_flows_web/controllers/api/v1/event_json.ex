defmodule GoodFlowsWeb.Api.V1.EventJSON do
  @moduledoc """
  Renders project events. `actor` is `user_id`, `key_id` and `channel`
  (null for an event recorded before channels were stored); it is null
  for server-made events and for an event without a channel whose member
  and key are both deleted. Public keys (`redact?: true`) see `actor` null,
  `note` null in `scenario_set_rejected`, `answer_recorded`,
  `task_created` and `policy_version_created` events, `ticket` null in
  `defect_recorded` events, and `description` null in `change_updated`
  events; a field absent from an event is never added,
  and stored rows do not change.
  """

  alias GoodFlows.Accounts.AccountUser
  alias GoodFlows.ProjectEvents.Event

  @noted ~w(scenario_set_rejected answer_recorded task_created policy_version_created)

  @doc "Renders one page of events."
  def index(%{events: events, next_cursor: next_cursor, redact?: redact?}) do
    %{data: Enum.map(events, &event(&1, redact?)), next_cursor: next_cursor}
  end

  @doc """
  One event exactly as the feed renders it to a private (`sk_`) key, with
  `actor_membership` preloaded. Webhook deliveries carry it
  (`GoodFlows.Webhooks`).
  """
  @spec sk_event(Event.t()) :: map()
  def sk_event(%Event{} = event), do: event(event, false)

  defp event(%Event{} = event, redact?) do
    %{
      id: event.id,
      type: event.type,
      number: event.change_request_number,
      data: data(event, redact?),
      actor: actor(event, redact?),
      inserted_at: DateTime.to_iso8601(event.inserted_at)
    }
  end

  defp data(%Event{type: type, data: %{"note" => _note} = data}, true) when type in @noted,
    do: %{data | "note" => nil}

  defp data(%Event{type: "defect_recorded", data: %{"ticket" => _ticket} = data}, true),
    do: %{data | "ticket" => nil}

  # Public keys cannot read a change's description, so its edits hide it too.
  defp data(%Event{type: "change_updated", data: %{"description" => _text} = data}, true),
    do: %{data | "description" => nil}

  defp data(%Event{data: data}, _redact?), do: data

  defp actor(_event, true), do: nil

  defp actor(%Event{actor_membership_id: nil, actor_key_id: nil, actor_channel: nil}, false),
    do: nil

  defp actor(%Event{} = event, false) do
    user_id =
      case event.actor_membership do
        %AccountUser{user_id: id} -> id
        _other -> nil
      end

    %{user_id: user_id, key_id: event.actor_key_id, channel: event.actor_channel}
  end
end
