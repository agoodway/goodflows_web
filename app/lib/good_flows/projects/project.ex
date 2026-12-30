defmodule GoodFlows.Projects.Project do
  @moduledoc """
  An account-owned project addressed by its `slug`. A project groups the
  account's Spry recipes, uploaded test reports, stored workflow runs,
  change requests, verify runs, stored changes, releases and deployments; recipe names are unique within a
  project, and its cache entries, cache keys, review policy versions,
  feature index versions and events are deleted with it.

  `default_branch` names the project's fallback cache scope: the scope whose
  string equals it. It follows the cache scope rule
  (`GoodFlows.Caches.Rules`), defaults to `main`, and is not validated as a
  Git branch name. Projects start private. Public metadata can be edited
  independently of visibility.

  The slug is 1 to 64 bytes matching `[a-z0-9][a-z0-9_-]*` and is unique
  within an account. There is no rename: the slug is the public name.
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias GoodFlows.Accounts.Account
  alias GoodFlows.Caches.Rules
  alias GoodFlows.ChangeRequests.ChangeRequest
  alias GoodFlows.Spry.Recipe
  alias GoodFlows.TestReports.Report
  alias GoodFlows.VerifyRuns.Run, as: VerifyRun
  alias GoodFlows.WorkflowRuns.Run

  @type t :: %__MODULE__{}

  @slug_format ~r/\A[a-z0-9][a-z0-9_-]*\z/
  @max_slug_bytes 64
  @text_limits [name: 120, description: 300, install_command: 512]
  @url_fields [:homepage_url, :repository_url]
  @max_url_bytes 2048
  @editable_fields [:default_branch, :visibility] ++ Keyword.keys(@text_limits) ++ @url_fields

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "projects" do
    field :slug, :string
    field :default_branch, :string, default: "main"
    field :visibility, Ecto.Enum, values: [:private, :public], default: :private
    field :name, :string
    field :description, :string
    field :homepage_url, :string
    field :repository_url, :string
    field :install_command, :string
    # Set while the project is archived; see `GoodFlows.Projects.archive_project/2`.
    field :archived_at, :utc_datetime_usec

    # Last change request number handed out; see `GoodFlows.ChangeRequests`.
    field :change_request_seq, :integer, default: 0
    field :events_deleted_through, :integer

    belongs_to :account, Account
    has_many :recipes, Recipe
    has_many :test_reports, Report
    has_many :workflow_runs, Run
    has_many :change_requests, ChangeRequest
    has_many :verify_runs, VerifyRun
    has_many :stored_changes, GoodFlows.StoredChanges.Change
    has_many :releases, GoodFlows.Releases.Release
    has_many :deployments, GoodFlows.Deployments.Deployment

    timestamps(type: :utc_datetime_usec)
  end

  @doc "Whether the project is archived."
  @spec archived?(t()) :: boolean()
  def archived?(%__MODULE__{archived_at: archived_at}), do: archived_at != nil

  @doc "Human-readable description of the slug rule, for error messages."
  @spec slug_rule() :: String.t()
  def slug_rule,
    do:
      "1 to #{@max_slug_bytes} bytes of lowercase letters, digits, `_`, and `-`, " <>
        "starting with a letter or digit"

  @doc "Whether `slug` satisfies the project slug rule."
  @spec valid_slug?(term()) :: boolean()
  def valid_slug?(slug) when is_binary(slug) do
    byte_size(slug) in 1..@max_slug_bytes and Regex.match?(@slug_format, slug)
  end

  def valid_slug?(_slug), do: false

  @doc "Builds a changeset for creating a project."
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(project, attrs) do
    project
    |> update_changeset(attrs)
    |> cast(attrs, [:slug])
    |> validate_required([:slug])
    |> validate_length(:slug, min: 1, max: @max_slug_bytes, count: :bytes)
    |> validate_format(:slug, @slug_format, message: "must be #{slug_rule()}")
    |> unique_constraint(:slug,
      name: :projects_account_id_slug_index,
      message: "has already been taken by another project in this account"
    )
  end

  @doc "Settings accepted on both creation and update. The slug is immutable."
  @spec editable_fields() :: [atom()]
  def editable_fields, do: @editable_fields

  @doc "Validates project settings. Only explicit nulls clear optional metadata."
  @spec update_changeset(t(), map()) :: Ecto.Changeset.t()
  def update_changeset(project, attrs) do
    project
    |> change()
    |> cast(attrs, @editable_fields, empty_values: [], message: &cast_error/2)
    |> validate_required([:default_branch])
    |> validate_required([:visibility], message: "must be private or public")
    |> validate_change(:default_branch, fn :default_branch, value ->
      if Rules.valid_scope?(value),
        do: [],
        else: [default_branch: "must be #{Rules.scope_rule()}"]
    end)
    |> validate_metadata()
  end

  defp cast_error(:visibility, _), do: "must be private or public"
  defp cast_error(_field, _), do: "must be a string"

  defp validate_metadata(changeset) do
    Enum.reduce(Keyword.keys(@text_limits) ++ @url_fields, changeset, fn field, acc ->
      validate_change(acc, field, &metadata_errors/2)
    end)
  end

  defp metadata_errors(field, value) when field in @url_fields do
    uri = if byte_size(value) <= @max_url_bytes, do: URI.new(value)

    case uri do
      {:ok, %URI{scheme: "https", host: host, userinfo: nil}} when host not in [nil, ""] ->
        []

      _ ->
        [
          {field,
           "must be an HTTPS URL of at most #{@max_url_bytes} bytes with a host and no userinfo, whitespace or controls"}
        ]
    end
  end

  defp metadata_errors(field, value) do
    limit = Keyword.fetch!(@text_limits, field)

    if byte_size(value) in 1..limit and String.valid?(value) and
         String.trim(value) != "" and not Regex.match?(~r/[\p{Cc}\p{Zl}\p{Zp}]/u, value) do
      []
    else
      [{field, "must be 1 to #{limit} UTF-8 bytes, not blank, on one line without controls"}]
    end
  end

  @doc """
  Builds the delete changeset; refuses while any recipe, test report,
  workflow run, change request, verify run, or stored change belongs to
  the project.
  """
  @spec delete_changeset(t()) :: Ecto.Changeset.t()
  def delete_changeset(project) do
    project
    |> change()
    |> no_assoc_constraint(:recipes, name: :recipes_project_id_fkey)
    |> no_assoc_constraint(:test_reports, name: :test_reports_project_id_fkey)
    |> no_assoc_constraint(:workflow_runs, name: :workflow_runs_project_id_fkey)
    |> no_assoc_constraint(:change_requests, name: :change_requests_project_id_fkey)
    |> no_assoc_constraint(:verify_runs, name: :verify_runs_project_id_fkey)
    |> no_assoc_constraint(:stored_changes, name: :stored_changes_project_id_fkey)
    |> no_assoc_constraint(:releases, name: :releases_project_id_fkey)
    |> no_assoc_constraint(:deployments, name: :deployments_project_id_fkey)
  end
end
