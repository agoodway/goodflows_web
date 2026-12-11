defmodule GoodFlowsWeb.ProjectComponents do
  @moduledoc """
  `visibility_badge/1` marks visibility in the projects table, overview and
  read-only settings. `default_branch_input/1` is the branch field in the
  project dialogs and settings form.
  """
  use Phoenix.Component
  import GoodFlowsWeb.CoreComponents

  attr :visibility, :atom, required: true, values: [:private, :public]

  def visibility_badge(assigns) do
    ~H"""
    <.status_badge :if={@visibility == :public} kind="primary">Public</.status_badge>
    <.status_badge :if={@visibility == :private}>Private</.status_badge>
    """
  end

  attr :field, Phoenix.HTML.FormField, required: true
  attr :hint, :string, default: "Cache lookups fall back to this branch's scope."

  def default_branch_input(assigns) do
    ~H"""
    <.input
      field={@field}
      type="text"
      label="Default branch"
      autocomplete="off"
      phx-debounce="300"
      hint={@hint}
    />
    """
  end
end
