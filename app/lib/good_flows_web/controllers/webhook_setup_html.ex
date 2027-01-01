defmodule GoodFlowsWeb.WebhookSetupHTML do
  @moduledoc "The service webhook setup page (`GoodFlowsWeb.WebhookSetupController`)."
  use GoodFlowsWeb, :html

  embed_templates "webhook_setup_html/*"

  @doc "The setup's state in words."
  def state_text(%{state: "verifying"}),
    do: "Key received. Checking that the receiver answers 200 to a verification ping…"

  def state_text(%{state: "active", url_host: host}),
    do: "Active. The receiver accepted the key, and new events now go to #{host}."

  def state_text(%{state: "disabled", disabled_reason: reason}), do: "Not active: #{reason}."

  def state_text(_hook),
    do: "This webhook was registered again, so this link no longer applies."

  @doc "Why a link no longer works."
  def problem_text(:expired),
    do:
      "This setup link expired 15 minutes after it was made, and nothing was changed. " <>
        "Register the webhook again for a new link."

  def problem_text(:used),
    do:
      "A key was already submitted with this link, and a link takes one key. " <>
        "Register the webhook again for a new link."

  def problem_text(:paused),
    do:
      "This webhook is paused because service access is off or its project is archived. " <>
        "Once service access is back and the project is unarchived, this page shows the " <>
        "webhook's state again, and a link that has not taken a key yet works again until " <>
        "it expires 15 minutes after it was made."

  def problem_text(:invalid_key),
    do: "Enter the key the receiver expects: 1 to 4096 visible ASCII characters, with no spaces."

  def problem_text(_invalid),
    do:
      "This setup link does not work: it was replaced by a newer registration, was " <>
        "canceled, or its connection lost access. Nothing was changed. Register the " <>
        "webhook again for a new link."
end
