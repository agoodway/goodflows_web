defmodule GoodFlows.MCPScopeBypassTest do
  # The request the scope check reads must be the request Arbor runs. Each
  # variant sends a tool call in a shape the check once read differently, or
  # not at all, through the endpoint's own body parsers.
  use GoodFlows.MCPCase, async: false

  import GoodFlows.ChangeRequestFixtures, only: [create_cr: 3]
  import GoodFlows.SpryFixtures, only: [project_fixture: 1]
  import GoodFlows.StoredChangeFixtures, only: [store_change!: 3]

  alias GoodFlows.Accounts
  alias GoodFlows.ChangeRequests.ChangeRequest
  alias GoodFlows.Repo
  alias GoodFlows.StoredChanges.Change
  alias GoodFlowsWeb.ConnCase
  alias Plug.Adapters.Test.Conn, as: TestConn
  alias Plug.Conn.Query

  @protocol "2026-07-28"
  @json "application/json"
  @form "application/x-www-form-urlencoded"

  setup :setup_mcp_account

  setup %{user: user, account: account} do
    project = project_fixture(account)
    {key, sk} = api_key_fixture(Accounts.get_account_user(user, account), %{type: :private})

    %{
      project: project,
      key: key,
      api: ConnCase.api_conn(sk),
      read: access_token(user, account, scope: "mcp:read")
    }
  end

  # A call of `tool` that changes a row of its own, and how to read that row.
  defp target(ctx, "close_change_request") do
    branch = %{"source_branch" => "b#{System.unique_integer([:positive])}"}
    %{"number" => number} = create_cr(ctx.api, ctx.project.slug, branch)

    {call("close_change_request", %{"project" => ctx.project.slug, "number" => number}),
     fn -> Repo.get_by!(ChangeRequest, project_id: ctx.project.id, number: number) end}
  end

  defp target(ctx, "move_change") do
    id = "change-#{System.unique_integer([:positive])}"
    store_change!(ctx.project, ctx.key, id)
    move = %{"project" => ctx.project.slug, "change_id" => id, "to" => "abandoned"}

    {call("move_change", move),
     fn -> Repo.get_by!(Change, project_id: ctx.project.id, change_id: id) end}
  end

  # Not `Phoenix.ConnTest.post/3`: it refuses a body without a content type.
  defp send_body(ctx, token, type, headers, body) do
    headers = [{"authorization", "Bearer " <> token}, {"accept", "application/json"} | headers]
    headers = if type, do: [{"content-type", type} | headers], else: headers

    headers
    |> Enum.reduce(build_conn(), fn {key, value}, conn -> put_req_header(conn, key, value) end)
    |> TestConn.conn(:post, mcp_path(ctx.account), body)
    |> @endpoint.call(@endpoint.init([]))
  end

  # A session refuses an id it has seen, which would hide a call that runs.
  defp id, do: System.unique_integer([:positive])

  defp request(method, params),
    do: %{"jsonrpc" => "2.0", "id" => id(), "method" => method, "params" => params}

  defp call(tool, arguments),
    do: request("tools/call", %{"name" => tool, "arguments" => arguments})

  # The same call as a stateless request, with the headers it needs.
  defp stateless(call) do
    meta = %{
      "io.modelcontextprotocol/protocolVersion" => @protocol,
      "io.modelcontextprotocol/clientCapabilities" => %{}
    }

    {put_in(call, ["params", "_meta"], meta),
     [
       {"mcp-protocol-version", @protocol},
       {"mcp-method", call["method"]},
       {"mcp-name", call["params"]["name"]}
     ]}
  end

  # The headers of an initialized session, in the revision that has batches.
  defp session(ctx, token) do
    params = %{
      "protocolVersion" => "2025-03-26",
      "capabilities" => %{},
      "clientInfo" => %{"name" => "test", "version" => "1"}
    }

    conn = send_body(ctx, token, @json, [], Jason.encode!(request("initialize", params)))
    assert %{"result" => %{"serverInfo" => _}} = json_response(conn, 200)
    headers = for id <- get_resp_header(conn, "mcp-session-id"), do: {"mcp-session-id", id}
    assert [_id] = headers

    note = Jason.encode!(%{"jsonrpc" => "2.0", "method" => "notifications/initialized"})
    assert send_body(ctx, token, @json, headers, note).status == 202
    headers
  end

  defp multipart(params) do
    fields =
      for {name, value} <- params |> Query.encode() |> URI.query_decoder() do
        ~s(--XX\r\ncontent-disposition: form-data; name="#{name}"\r\n\r\n#{value}\r\n)
      end

    Enum.join(fields) <> "--XX--\r\n"
  end

  # {name, content type, headers, body} for one call, and the status it gets.
  defp variants(call, session) do
    {request, headers} = stateless(call)
    json = Jason.encode!(request)
    in_session = Jason.encode!(call)
    ping = request("ping", %{})
    keyed = Map.put(call, "_json", [])
    form = %{"_json" => call}

    [
      {403, "JSON", @json, headers, json},
      {403, "+json", "application/vnd.x+json", headers, json},
      {400, "text/plain", "text/plain", headers, json},
      {400, "octet-stream", "application/octet-stream", headers, json},
      {400, "text/json", "text/json", headers, json},
      {400, "malformed content type", "json", headers, json},
      {400, "no content type", nil, headers, json},
      {403, "extra _json", @json, headers, Jason.encode!(Map.put(request, "_json", []))},
      {400, "under _json", @json, headers, Jason.encode!(%{"_json" => request})},
      {400, "form", @form, headers, Query.encode(%{"_json" => request})},
      {400, "multipart", "multipart/form-data; boundary=XX", headers,
       multipart(%{"_json" => request})},
      {403, "session, JSON", @json, session, in_session},
      {400, "session, text/plain", "text/plain", session, in_session},
      {400, "session, no content type", nil, session, in_session},
      {403, "session, extra _json", @json, session, Jason.encode!(keyed)},
      {400, "session, under _json", @json, session, Jason.encode!(form)},
      {400, "session, form", @form, session, Query.encode(form)},
      {400, "session, multipart", "multipart/form-data; boundary=XX", session, multipart(form)},
      {403, "batch", @json, session, Jason.encode!([ping, call])},
      {403, "batch, extra _json", @json, session, Jason.encode!([keyed])},
      {403, "nested batch", @json, session, Jason.encode!([[call]])},
      {400, "batch, text/plain", "text/plain", session, Jason.encode!([call])},
      {400, "batch, no content type", nil, session, Jason.encode!([call])}
    ]
  end

  for tool <- ["close_change_request", "move_change"] do
    test "a read token cannot run #{tool}, however the call is sent", ctx do
      session = session(ctx, ctx.read)
      {call, _row} = target(ctx, unquote(tool))

      expected =
        for {status, name, _, _, _} <- variants(call, session), do: {name, :unchanged, status}

      # Each variant gets a row of its own, so a failure lists every one that ran.
      results =
        for {variant, _, _} <- expected do
          {call, row} = target(ctx, unquote(tool))
          before = row.()
          {_, _, type, headers, body} = call |> variants(session) |> List.keyfind!(variant, 1)
          conn = send_body(ctx, ctx.read, type, headers, body)
          {variant, if(row.() == before, do: :unchanged, else: :ran), conn.status}
        end

      assert results == expected
    end
  end

  test "a call that does not name its tool as text is refused", ctx do
    session = session(ctx, ctx.read)

    for params <- [%{}, %{"name" => ["close_change_request"]}, []] do
      body = Jason.encode!(request("tools/call", params))
      conn = send_body(ctx, ctx.read, @json, session, body)
      assert json_response(conn, 403)["error"] == "insufficient_scope"
    end
  end

  test "a read token still reads: one call, in a session and in a batch", ctx do
    call = call("list_projects", %{})
    {request, headers} = stateless(call)
    session = session(ctx, ctx.read)
    projects = &(&1["result"]["structuredContent"]["data"] |> Enum.map(fn p -> p["slug"] end))
    slugs = [ctx.project.slug]

    for type <- [@json, "application/json; charset=utf-8"] do
      conn = send_body(ctx, ctx.read, type, headers, Jason.encode!(request))
      assert projects.(json_response(conn, 200)) == slugs
    end

    conn = send_body(ctx, ctx.read, @json, session, Jason.encode!(call))
    assert projects.(json_response(conn, 200)) == slugs

    ping = request("ping", %{})
    batch = [ping, call("list_projects", %{})]
    conn = send_body(ctx, ctx.read, @json, session, Jason.encode!(batch))

    answers = Map.new(json_response(conn, 200), &{&1["id"], &1})
    assert %{"result" => %{}} = answers[ping["id"]]
    read = answers[List.last(batch)["id"]]
    assert projects.(read) == slugs
  end

  test "a token with the scope still writes in a batch", ctx do
    {call, row} = target(ctx, "close_change_request")
    session = session(ctx, ctx.mcp.token)
    conn = send_body(ctx, ctx.mcp.token, @json, session, Jason.encode!([call]))
    assert [%{"result" => %{"structuredContent" => _}}] = json_response(conn, 200)
    assert row.().state == "closed"
  end
end
