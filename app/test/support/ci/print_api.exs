# Writes the OpenAPI document of the project in the current directory, and the
# minimum CLI version its version route names, to a file as JSON:
#
#     mix run --no-start print_api.exs OUTPUT
#
# GoodFlows.CI.ApiReader also runs it in older commits, so it may use only what
# those have: the endpoint, the router and the public routes.
[output] = System.argv()

{:ok, _} = Application.ensure_all_started(:phoenix)
# Not serving, but the document's server address comes from its configuration.
{:ok, _} = GoodFlowsWeb.Endpoint.start_link(server: false)

router = GoodFlowsWeb.Router

get = fn path ->
  if Phoenix.Router.route_info(router, "GET", path, "localhost") != :error do
    %{status: 200, resp_body: body} = router.call(Plug.Test.conn(:get, path), router.init([]))
    Jason.decode!(body)
  end
end

%{} = document = get.("/api/v1/openapi")
minimum = get_in(get.("/api/v1/version") || %{}, ["data", "minimum_cli_version"])

File.write!(output, Jason.encode!(%{document: document, minimum_cli_version: minimum}))
