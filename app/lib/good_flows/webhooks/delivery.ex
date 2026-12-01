defmodule GoodFlows.Webhooks.Delivery do
  @moduledoc """
  One event a webhook still owes: created after the event commits
  (`GoodFlows.Webhooks.fan_out/1`) and deleted once delivered, failed,
  dropped 24 hours after the event (`expires_at`), or when the webhook is
  disabled or deleted. `next_attempt_at` is when it may be sent next and
  `attempts` how many times it was sent.
  """
  use Ecto.Schema

  alias GoodFlows.ProjectEvents.Event
  alias GoodFlows.Webhooks.Webhook

  @type t :: %__MODULE__{}

  schema "project_webhook_deliveries" do
    field :attempts, :integer, default: 0
    field :next_attempt_at, :utc_datetime_usec
    field :expires_at, :utc_datetime_usec
    field :inserted_at, :utc_datetime_usec

    belongs_to :webhook, Webhook, type: :binary_id
    belongs_to :event, Event
  end
end
