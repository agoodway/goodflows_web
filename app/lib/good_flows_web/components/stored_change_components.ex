defmodule GoodFlowsWeb.StoredChangeComponents do
  @moduledoc """
  Stored change pieces shared by `GoodFlowsWeb.StoredChangeLive.Index`
  (the Changes list), `GoodFlowsWeb.StoredChangeLive.Show` (a change's
  detail page) and the Changes card of `GoodFlowsWeb.ProjectLive.Show`:

  - `change_status_badge/1`: a change state in words.
    `ready_for_agent` is `primary`, `backlog` and `ready_for_human` are
    `neutral` with a dot, and the other states are `neutral`.
  - `change_type/1`: a change's or a version's type (Feature, Fix or Chore)
    as a tag, on cards, list rows, the detail page and the approve dialog.
  - `validity_badge/1`: whether a version is valid, invalid or not
    validated (list rows and the detail page).
  - `push_empty_state/1`: the empty state of a project with no stored
    changes, explaining creating a change with New change (when it is
    offered) or through the API and then pushing its files.
  - `not_given/1`: the muted text of a field the server stored as null.
  - `change_priority/1`, `change_assignee/1` and `change_tags/1`: the
    work fields, `Unassigned` and `No tags` when unset. Each tag is a
    `.change-tag` chip colored by its `data-color`, its name as text.

  With `quiet`, for the cards and rows people scan, an unset work field is
  only read by assistive technology and only an invalid version gets a
  badge.
  """
  use Phoenix.Component
  use GoodFlowsWeb, :verified_routes

  import GoodFlowsWeb.CoreComponents

  alias GoodFlows.StoredChanges.Change

  @statuses %{
    "backlog" => "Backlog",
    "ready_for_human" => "Ready for human",
    "ready_for_agent" => "Ready for agent",
    "in_progress" => "In progress",
    "in_review" => "In review",
    "done" => "Done",
    "abandoned" => "Abandoned"
  }

  @doc "Renders a stored change state with `status_badge/1`."
  attr :status, :string, required: true

  def change_status_badge(assigns) do
    assigns = assign(assigns, :label, Map.get(@statuses, assigns.status, assigns.status))

    ~H"""
    <.status_badge
      kind={if @status == "ready_for_agent", do: "primary", else: "neutral"}
      dot={@status in ~w(backlog ready_for_human)}
    >
      {@label}
    </.status_badge>
    """
  end

  @types %{"feature" => "Feature", "fix" => "Fix", "chore" => "Chore"}

  @doc "A change type in words."
  @spec type_label(String.t()) :: String.t()
  def type_label(type), do: Map.fetch!(@types, type)

  @doc "Renders the type of a stored change or of one of its versions."
  attr :id, :string, required: true
  attr :of, :any, required: true, doc: "the change or the version"

  def change_type(assigns) do
    ~H"""
    <span id={@id} class="inline-flex">
      <span class="sr-only">Type</span>
      <.tag>{type_label(Change.type(@of))}</.tag>
    </span>
    """
  end

  @doc """
  Renders a version's validity with `status_badge/1`: `true` is a
  `primary` Valid, `false` an `error` Invalid, and `nil` (never validated,
  or no version) a `neutral` Not validated.
  """
  attr :valid, :any, required: true
  attr :quiet, :boolean, default: false, doc: "plain text unless invalid"

  def validity_badge(%{quiet: true, valid: valid} = assigns) when valid != false do
    ~H"""
    <span class="flex items-center gap-1 whitespace-nowrap text-xs text-muted">
      <.icon :if={@valid} name="hero-check-micro" class="size-3.5 text-primary" />{if @valid,
        do: "Valid",
        else: "Not validated"}
    </span>
    """
  end

  def validity_badge(assigns) do
    ~H"""
    <.status_badge :if={@valid == true} kind="primary">Valid</.status_badge>
    <.status_badge :if={@valid == false} kind="error">Invalid</.status_badge>
    <.status_badge :if={@valid == nil} kind="neutral">Not validated</.status_badge>
    """
  end

  @doc """
  Renders the empty state of a project with no stored changes. With
  `new_change`, it offers the New change button (`phx-click="new_change"`).
  """
  attr :id, :string, required: true
  attr :account, :any, required: true
  attr :new_change, :boolean, default: false

  def push_empty_state(assigns) do
    ~H"""
    <.empty_state id={@id} icon="hero-document-duplicate" title="No changes stored yet">
      <%= if @new_change do %>
        Create a change with New change, or with an API key through <code>POST /changes</code>
        under this project's API. Then push its files to <code>POST /changes/&lt;id&gt;/versions</code>: each push of the change's
        <code>goodflows/changes/&lt;id&gt;/</code> directory is stored here as a new version.
      <% else %>
        Create a change with an API key through <code>POST /changes</code>
        under this project's API, then push its files to <code>POST /changes/&lt;id&gt;/versions</code>: each push of the change's
        <code>goodflows/changes/&lt;id&gt;/</code> directory is stored here as a new version.
      <% end %>
      <:actions>
        <.button
          :if={@new_change}
          id={"#{@id}-new-change"}
          variant="primary"
          icon="hero-plus"
          phx-click="new_change"
        >
          New change
        </.button>
        <.button
          id={"#{@id}-api-keys"}
          variant="outline"
          navigate={~p"/dashboard/accounts/#{@account.slug}/api-keys"}
        >
          API keys
        </.button>
      </:actions>
    </.empty_state>
    """
  end

  @doc "Renders the muted text of a field stored as null."
  attr :label, :string, default: "Not given"

  def not_given(assigns) do
    ~H|<span class="text-muted">{@label}</span>|
  end

  @priorities %{
    none: "None",
    low: "Low",
    medium: "Medium",
    high: "High",
    urgent: "Urgent"
  }

  @doc "A count with its noun, such as `1 error` or `5 errors`."
  @spec count_noun(non_neg_integer(), String.t()) :: String.t()
  def count_noun(1, noun), do: "1 #{noun}"
  def count_noun(n, noun), do: "#{n} #{noun}s"

  @doc "A priority (`:none` to `:urgent`) in words."
  @spec priority_label(atom() | String.t()) :: String.t()
  def priority_label(priority) when is_binary(priority),
    do: priority |> String.to_existing_atom() |> priority_label()

  def priority_label(priority), do: Map.fetch!(@priorities, priority)

  @doc "Renders a change's priority in words, `None` muted."
  attr :id, :string, required: true
  attr :priority, :atom, required: true
  attr :quiet, :boolean, default: false, doc: "hides None and stresses High and Urgent"

  def change_priority(assigns) do
    ~H"""
    <span
      id={@id}
      class={[
        "whitespace-nowrap text-xs",
        @priority == :none && if(@quiet, do: "sr-only", else: "text-muted"),
        @quiet && @priority in [:high, :urgent] && "font-semibold text-base-content"
      ]}
    >
      {priority_label(@priority)}
    </span>
    """
  end

  @doc "Renders a change's assignee email, or that it is unassigned."
  attr :id, :string, required: true
  attr :assignee, :any, required: true
  attr :quiet, :boolean, default: false, doc: "hides Unassigned and wraps an email before its @"

  def change_assignee(%{quiet: true, assignee: %{user: user}} = assigns) do
    [name, domain] = String.split(user.email, "@", parts: 2)
    assigns = assign(assigns, name: name, domain: domain)

    ~H"""
    <span id={@id} class="wrap-anywhere text-xs">{@name}<wbr />@{@domain}</span>
    """
  end

  def change_assignee(assigns) do
    ~H"""
    <span id={@id} class={["break-all text-xs", @quiet && "sr-only"]}>
      <%= if @assignee do %>
        {@assignee.user.email}
      <% else %>
        <span class="whitespace-nowrap text-muted">Unassigned</span>
      <% end %>
    </span>
    """
  end

  @doc """
  Renders a change's tags by name ignoring case, as the API lists them,
  each in its color with its name as text, or `No tags`.
  """
  attr :id, :string, required: true
  attr :tags, :list, required: true
  attr :class, :any, default: nil
  attr :quiet, :boolean, default: false, doc: "hides No tags"

  def change_tags(assigns) do
    assigns =
      update(
        assigns,
        :tags,
        &Enum.sort_by(&1, fn tag -> {String.downcase(tag.name), tag.name} end)
      )

    ~H"""
    <span
      id={@id}
      class={if @quiet and @tags == [], do: "sr-only", else: ["flex flex-wrap gap-1", @class]}
    >
      <span
        :for={tag <- @tags}
        class="change-tag"
        data-color={tag.color}
        title={"#{tag.name} (#{tag.color})"}
      >
        {tag.name}
      </span>
      <span :if={@tags == []} class="text-xs text-muted">No tags</span>
    </span>
    """
  end
end
