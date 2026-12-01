defmodule GoodFlowsWeb.Breadcrumbs do
  @moduledoc "Breadcrumb items shared by the dashboard's pages."
  use GoodFlowsWeb, :verified_routes

  alias GoodFlows.Accounts.Account
  alias GoodFlows.Projects
  alias GoodFlows.Projects.Project

  @doc """
  The project's breadcrumb: a menu of the account's projects, each linking
  to its overview. Pass `current_page?: true` on the overview itself, so the
  crumb is the current page instead of a link back to it.
  """
  @spec project(Account.t(), Project.t(), keyword()) :: map()
  def project(%Account{} = account, %Project{} = project, opts \\ []) do
    overview = ~p"/dashboard/accounts/#{account.slug}/projects/#{project.slug}"

    menu =
      for p <- Projects.list_projects(account) do
        %{
          label: p.slug,
          to: ~p"/dashboard/accounts/#{account.slug}/projects/#{p.slug}",
          current: p.id == project.id
        }
      end

    if opts[:current_page?],
      do: %{label: project.slug, menu: menu},
      else: %{label: project.slug, to: overview, menu: menu}
  end
end
