defmodule GoodFlowsWeb.ReleaseComponents do
  @moduledoc """
  Release pieces shared by `GoodFlowsWeb.ReleaseLive.Index` and
  `GoodFlowsWeb.ReleaseLive.Show`:

  - `release_status_badge/1`: `published` is `primary`, `draft` is
    `neutral` with a dot.
  - `format_bytes/1`: a byte count with thousands separators.
  - `deployment_status_badge/1`: `succeeded` is `primary`, `failed` is
    `error`, `in_progress` is `neutral` with a dot.
  - `environment_dom_id/1`: a DOM id fragment for an environment name,
    which may hold any character.

  `GoodFlowsWeb.ProjectLive.Show` uses the deployment pieces for its
  Environments card.
  """
  use Phoenix.Component

  import GoodFlowsWeb.CoreComponents

  @doc "Renders a release status with `status_badge/1`."
  attr :status, :string, required: true

  def release_status_badge(assigns) do
    ~H"""
    <.status_badge
      kind={if @status == "published", do: "primary", else: "neutral"}
      dot={@status == "draft"}
    >
      {if @status == "published", do: "Published", else: "Draft"}
    </.status_badge>
    """
  end

  @doc "Renders a deployment status with `status_badge/1`."
  attr :status, :string, required: true

  def deployment_status_badge(assigns) do
    ~H"""
    <.status_badge
      kind={
        case @status do
          "succeeded" -> "primary"
          "failed" -> "error"
          _in_progress -> "neutral"
        end
      }
      dot={@status == "in_progress"}
    >
      {case @status do
        "succeeded" -> "Succeeded"
        "failed" -> "Failed"
        _in_progress -> "In progress"
      end}
    </.status_badge>
    """
  end

  @doc "A DOM id fragment for an environment name: its URL-safe Base64."
  @spec environment_dom_id(String.t()) :: String.t()
  def environment_dom_id(name), do: Base.url_encode64(name, padding: false)

  @doc "A byte count with thousands separators, such as `1,024`."
  @spec format_bytes(non_neg_integer()) :: String.t()
  def format_bytes(n) do
    n
    |> Integer.to_string()
    |> String.reverse()
    |> String.replace(~r/(\d{3})(?=\d)/, "\\1,")
    |> String.reverse()
  end
end
