defmodule GoodFlowsWeb.SentryScrubber do
  @moduledoc """
  Request body scrubber for `Sentry.PlugContext`. Raw-body uploads (see
  `GoodFlowsWeb.Plugs.BodyParsers.raw_body_route?/1`: test reports, and
  `POST` workflow runs) send no body data to Sentry. Their body is not
  parsed in the endpoint. Cache routes (`/api/v1/projects/:project/caches`)
  send none either: their exchanges carry presigned URLs, which are bearer
  credentials. Code review routes send none whatever the method: a review
  sent to one with no route, such as a `PUT`, is parsed in the endpoint, and
  findings must not leave the server. Raw-body and code review paths match
  percent-decoded, as the router matches them. Every other request, including
  `GET` workflow runs, uses `Sentry.PlugContext.default_body_scrubber/1`,
  without the arguments of any MCP tool call: a client may pass any tool a
  presigned URL that `get_verify_run` returned, such as in the note of an
  answer.
  """

  alias GoodFlowsWeb.Plugs.BodyParsers

  @doc "Returns the request data to attach to Sentry events for `conn`."
  @spec scrub(Plug.Conn.t()) :: map()
  def scrub(conn) do
    if BodyParsers.raw_body_route?(conn) or cache_route?(conn) or code_review_route?(conn),
      do: %{},
      else: conn |> Sentry.PlugContext.default_body_scrubber() |> drop_arguments()
  end

  defp drop_arguments(list) when is_list(list), do: Enum.map(list, &drop_arguments/1)

  defp drop_arguments(%{"_json" => value} = body) do
    body |> Map.delete("_json") |> drop_arguments() |> Map.put("_json", drop_arguments(value))
  end

  defp drop_arguments(%{"params" => %{"arguments" => _} = params} = request),
    do: %{request | "params" => Map.delete(params, "arguments")}

  defp drop_arguments(body), do: body

  @doc "Whether `conn` targets a cache route."
  @spec cache_route?(Plug.Conn.t()) :: boolean()
  def cache_route?(%Plug.Conn{path_info: ["api", "v1", "projects", _project, "caches" | _rest]}),
    do: true

  def cache_route?(%Plug.Conn{}), do: false

  @doc "Whether `conn` targets a change request's code reviews."
  @spec code_review_route?(Plug.Conn.t()) :: boolean()
  def code_review_route?(%Plug.Conn{} = conn) do
    match?(
      ["api", "v1", "projects", _project, "change-requests", _number, "code-reviews" | _rest],
      BodyParsers.decoded_path(conn)
    )
  end
end
