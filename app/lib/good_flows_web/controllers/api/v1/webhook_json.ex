defmodule GoodFlowsWeb.Api.V1.WebhookJSON do
  @moduledoc """
  Renders webhooks (`GoodFlowsWeb.Schemas.Webhook`). The URL and the
  `auth_token` are never rendered: only `url_host`, `url_sha256` and
  `has_auth_token`. The signing secret is rendered only by `show_secret/1`,
  for the responses that create it.
  """

  alias GoodFlows.Webhooks.Webhook

  @doc "Renders one webhook."
  def show(%{webhook: webhook}), do: %{data: webhook(webhook)}

  @doc "Renders one webhook with its new `signing_secret`."
  def show_secret(%{webhook: webhook}),
    do: %{data: Map.put(webhook(webhook), :signing_secret, webhook.signing_secret)}

  @doc "Renders a list of webhooks."
  def index(%{webhooks: webhooks}), do: %{data: Enum.map(webhooks, &webhook/1)}

  @doc "The WEBHOOK object of one webhook."
  def webhook(%Webhook{} = webhook) do
    %{
      id: webhook.id,
      change_request: webhook.change_request_number,
      types: webhook.types,
      url_host: webhook.url_host,
      url_sha256: webhook.url_sha256,
      has_auth_token: webhook.auth_token != nil,
      state: webhook.state,
      disabled_reason: webhook.disabled_reason,
      inserted_at: DateTime.to_iso8601(webhook.inserted_at),
      last_delivery: last_delivery(webhook)
    }
  end

  defp last_delivery(%Webhook{last_delivery_at: nil}), do: nil

  defp last_delivery(%Webhook{} = webhook) do
    %{
      event_id: webhook.last_delivery_event_id,
      at: DateTime.to_iso8601(webhook.last_delivery_at),
      status: webhook.last_delivery_status,
      error: webhook.last_delivery_error
    }
  end
end
