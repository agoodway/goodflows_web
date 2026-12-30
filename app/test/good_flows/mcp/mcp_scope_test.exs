defmodule GoodFlows.MCPScopeTest do
  @moduledoc """
  The scope check reads the request Arbor runs, whatever form the body has.

  Each form sends `close_change_request` and `list_projects`, first with a token
  that lacks the tool's scope and then with one that has it.
  """
  use GoodFlows.MCPCase, async: false

  import GoodFlows.ChangeRequestFixtures, only: [create_cr: 3]
  import GoodFlows.SpryFixtures, only: [project_fixture: 1]

  alias GoodFlows.Accounts
  alias GoodFlowsWeb.ConnCase
  alias Plug.Adapters.Test.Conn, as: TestConn
  alias Plug.Conn.Query

  @legacy "2025-03-26"

  setup :setup_mcp_account

  setup %{user: user, account: account} do
    project = project_fixture(account)
    {_key, sk} = api_key_fixture(Accounts.get_account_user(user, account), %{type: :private})
    api = ConnCase.api_conn(sk)
    %{"number" => number} = create_cr(api, project.slug, %{})

    tokens =
      Map.new(~w(mcp:read mcp:write), &{&1, access_token(user, account, scope: &1)})

    %{
      api: api,
      path: "/api/v1/projects/#{project.slug}/change-requests/#{number}",
      close: %{"project" => project.slug, "number" => number},
      tokens: tokens
    }
  end

  defp state(ctx), do: ctx.api |> get(ctx.path) |> json_response(200) |> get_in(~w(data state))

  # Posts one call of `tool`, put in a body by `form`, as a stateless request.
  defp send_modern(ctx, scope, tool, args, content_type, form) do
    body = "tools/call" |> mcp_request(%{"name" => tool, "arguments" => args}) |> form.()
    headers = [{"mcp-name", tool} | modern_headers("tools/call")] ++ content_type
    mcp_post_body(%{account: ctx.account, token: ctx.tokens[scope]}, body, headers)
  end

  # The same in an initialized session, the only place Arbor takes a batch.
  defp send_legacy(ctx, scope, tool, args, content_type, form) do
    mcp = %{account: ctx.account, token: ctx.tokens[scope]}
    json = [{"content-type", "application/json"}, {"accept", "application/json"}]

    started =
      mcp_post_body(
        mcp,
        Jason.encode!(%{
          "jsonrpc" => "2.0",
          "id" => 1,
          "method" => "initialize",
          "params" => %{
            "protocolVersion" => @legacy,
            "capabilities" => %{},
            "clientInfo" => %{"name" => "test", "version" => "1"}
          }
        }),
        json
      )

    assert started.status == 200
    [session] = get_resp_header(started, "mcp-session-id")

    headers = [
      {"accept", "application/json"},
      {"mcp-session-id", session},
      {"mcp-protocol-version", @legacy}
    ]

    initialized = Jason.encode!(%{"jsonrpc" => "2.0", "method" => "notifications/initialized"})
    mcp_post_body(mcp, initialized, headers ++ [{"content-type", "application/json"}])

    body =
      form.(%{
        "jsonrpc" => "2.0",
        "id" => 2,
        "method" => "tools/call",
        "params" => %{"name" => tool, "arguments" => args}
      })

    mcp_post_body(mcp, body, headers ++ content_type)
  end

  @json [{"content-type", "application/json"}]
  @ping %{"jsonrpc" => "2.0", "id" => 9, "method" => "ping"}

  defp single_forms do
    [
      {"a call", &Jason.encode!/1},
      {"a call as the only value of _json", &Jason.encode!(%{"_json" => &1})},
      {"a call beside an empty _json", &Jason.encode!(Map.put(&1, "_json", []))},
      {"a call beside a _json batch", &Jason.encode!(Map.put(&1, "_json", [@ping]))}
    ]
  end

  defp batch_forms do
    [
      {"a batch", &Jason.encode!([@ping, &1])},
      {"a batch under _json", &Jason.encode!(%{"_json" => [@ping, &1]})}
    ]
  end

  # The call as form fields under `_json`, where `Plug.Parsers` puts a batch.
  defp multipart(call) do
    fields =
      for {name, value} <- %{"_json" => call} |> Query.encode() |> URI.query_decoder() do
        ~s(--XX\r\ncontent-disposition: form-data; name="#{name}"\r\n\r\n#{value}\r\n)
      end

    Enum.join(fields) <> "--XX--\r\n"
  end

  for era <- [:modern, :legacy] do
    test "a #{era} call runs only with its tool's scope, in every form Arbor accepts", ctx do
      {send, forms} =
        case unquote(era) do
          :modern -> {&send_modern/6, single_forms()}
          :legacy -> {&send_legacy/6, single_forms() ++ batch_forms()}
        end

      for {label, form} <- forms do
        read = send.(ctx, "mcp:write", "list_projects", %{}, @json, form)
        assert response(read, 403) =~ "insufficient_scope", label
        close = send.(ctx, "mcp:read", "close_change_request", ctx.close, @json, form)
        assert response(close, 403) =~ "insufficient_scope", label
        assert state(ctx) == "draft", label

        read = send.(ctx, "mcp:read", "list_projects", %{}, @json, form)
        assert response(read, 200) =~ ctx.close["project"], label
      end

      {_label, form} = List.last(forms)
      close = send.(ctx, "mcp:write", "close_change_request", ctx.close, @json, form)
      assert response(close, 200)
      assert state(ctx) == "closed"
    end

    test "a #{era} body that was not parsed as JSON is refused and runs nothing", ctx do
      send =
        case unquote(era) do
          :modern -> &send_modern/6
          :legacy -> &send_legacy/6
        end

      types = [
        "",
        "text/plain",
        "text/json",
        "json",
        "application/x-json",
        "application/x-www-form-urlencoded"
      ]

      json = for type <- types, do: {[{"content-type", type}], &Jason.encode!/1}
      multipart = {[{"content-type", "multipart/form-data; boundary=XX"}], &multipart/1}

      for {headers, form} <- [{[], &Jason.encode!/1}, multipart | json],
          scope <- ~w(mcp:read mcp:write) do
        conn = send.(ctx, scope, "close_change_request", ctx.close, headers, form)

        assert json_response(conn, 415)["error"] == "unsupported_media_type", inspect(headers)
        assert state(ctx) == "draft", inspect(headers)
      end
    end
  end

  test "a call that hides its tool's name from the check needs every scope", ctx do
    forms = [
      {"no params", &Map.delete(&1, "params")},
      {"list params", &Map.put(&1, "params", [])},
      {"a list as the name", &put_in(&1, ["params", "name"], ["close_change_request"])},
      {"a nested batch", &[[&1]]}
    ]

    for {label, form} <- forms do
      encode = &(&1 |> form.() |> Jason.encode!())
      conn = send_legacy(ctx, "mcp:read", "close_change_request", ctx.close, @json, encode)
      assert response(conn, 403) =~ "insufficient_scope", label
      assert state(ctx) == "draft", label
    end
  end

  # The parsed body and the one the adapter still holds differ here, so a call
  # that Arbor read by itself would run without having been checked.
  test "the request that was checked is the one that runs", ctx do
    call = &mcp_request("tools/call", %{"name" => &1, "arguments" => &2})
    unread = "close_change_request" |> call.(ctx.close) |> Jason.encode!()

    headers = [
      {"authorization", "Bearer " <> ctx.tokens["mcp:read"]} | modern_headers("tools/call")
    ]

    for {name, status} <- [{"list_projects", 200}, {"close_change_request", 400}] do
      conn =
        (headers ++ [{"mcp-name", name} | @json])
        |> Enum.reduce(build_conn(), fn {key, value}, conn -> put_req_header(conn, key, value) end)
        |> TestConn.conn(:post, mcp_path(ctx.account), unread)
        |> Map.put(:body_params, call.("list_projects", %{}))
        |> @endpoint.call(@endpoint.init([]))

      assert conn.status == status, name
      assert state(ctx) == "draft", name
    end
  end

  test "a POST without a content type is refused", ctx do
    # ConnTest adds a type to a binary body, so the request has none.
    mcp = %{account: ctx.account, token: ctx.tokens["mcp:write"]}
    conn = mcp_post_body(mcp, nil, modern_headers("tools/call"))
    assert json_response(conn, 415)["error"] == "unsupported_media_type"
  end

  test "a JSON type with a suffix or a charset is still accepted", ctx do
    for type <- ["application/json; charset=utf-8", "application/vnd.mcp+json"] do
      headers = [{"content-type", type}]
      conn = send_modern(ctx, "mcp:read", "list_projects", %{}, headers, &Jason.encode!/1)
      assert response(conn, 200) =~ ctx.close["project"], type
    end
  end
end
