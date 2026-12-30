defmodule GoodFlowsWeb.CodeReviewBodyRulesTest do
  @moduledoc """
  The rules every JSON upload to a change request follows, on the code
  review route. `code_reviews_test.exs` covers the default limit at its
  boundary.
  """
  # Changes the global body limit.
  use GoodFlowsWeb.ConnCase, async: false

  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.CodeReviewFixtures
  import GoodFlows.SpryFixtures

  setup :api_setup

  setup ctx do
    slug = project_fixture(ctx.account).slug
    number = create_cr(ctx.sk_conn, slug)["number"]
    %{slug: slug, number: number, path: code_reviews_path(slug, number)}
  end

  defp put_limit(bytes) do
    previous = Application.fetch_env(:good_flows, :code_review_max_body_bytes)
    Application.put_env(:good_flows, :code_review_max_body_bytes, bytes)

    on_exit(fn ->
      case previous do
        {:ok, value} -> Application.put_env(:good_flows, :code_review_max_body_bytes, value)
        :error -> Application.delete_env(:good_flows, :code_review_max_body_bytes)
      end
    end)
  end

  defp send_with(conn, path, headers, body) do
    headers
    |> Enum.reduce(conn, fn {key, value}, conn -> put_req_header(conn, key, value) end)
    |> post(path, body)
  end

  defp unread?(conn, body), do: match?({:ok, ^body, _conn}, Plug.Conn.read_body(conn))

  test "a declared length over 2 MiB is 413 and the body is not read", ctx do
    body = Jason.encode!(code_review(sha(1)))
    headers = [{"content-type", "application/json"}, {"content-length", "2097153"}]
    conn = send_with(ctx.sk_conn, ctx.path, headers, body)

    assert json_response(conn, 413)
    assert unread?(conn, body)
    assert code_reviews(ctx.sk_conn, ctx.slug, ctx.number) == []
  end

  test "the server's configuration sets the limit", ctx do
    body = Jason.encode!(code_review(sha(1)))
    put_limit(byte_size(body))

    assert ctx.sk_conn |> post_json(ctx.path, body <> " ") |> json_response(413)
    assert code_reviews(ctx.sk_conn, ctx.slug, ctx.number) == []
    assert ctx.sk_conn |> post_json(ctx.path, body) |> json_response(201)
  end

  test "another content type or an encoded body is 415 and is not read", ctx do
    body = Jason.encode!(code_review(sha(1)))
    json = {"content-type", "application/json"}

    for headers <- [
          [{"content-type", "text/plain"}],
          [{"content-type", "application/json; charset=latin1"}],
          [json, {"content-encoding", "gzip"}]
        ] do
      conn = send_with(ctx.sk_conn, ctx.path, headers, body)
      assert json_response(conn, 415)
      assert unread?(conn, body)
    end

    assert code_reviews(ctx.sk_conn, ctx.slug, ctx.number) == []

    identity = [json, {"content-encoding", "identity"}]
    assert ctx.sk_conn |> send_with(ctx.path, identity, body) |> json_response(201)
  end

  test "malformed JSON is 400, broken value rules are 422, and neither echoes", ctx do
    review = code_review(sha(1), %{"report" => "SENTINEL"})
    valid = Jason.encode!(review)
    finding = &%{review | "findings" => [finding("note", &1)]}
    line = &(finding.(%{"path" => "SENTINEL", "line" => 77}) |> Jason.encode!() |> swap("77", &1))

    range =
      "has an integer that is out of range; " <>
        "send integers from -9007199254740991 to 9007199254740991"

    for {body, status, errors} <- [
          {String.trim_trailing(valid, "}"), 400, %{"detail" => "Body is not valid JSON"}},
          {swap(valid, "{", ~s({"report":"SENTINEL",)), 422,
           %{"body" => ["has a duplicate key"]}},
          {finding.(%{"title" => "SENTINEL\0"}), 422,
           %{"body" => ["must not contain NUL characters"]}},
          {line.("9007199254740992"), 422, %{"body" => [range]}},
          {line.("-9007199254740992"), 422, %{"body" => [range]}}
        ] do
      conn = post_json(ctx.sk_conn, ctx.path, body)
      assert json_response(conn, status)["errors"] == errors
    end

    for number <- ["4242.5", "4242.0", "4242e0"] do
      conn = post_json(ctx.sk_conn, ctx.path, line.(number))
      assert Map.keys(json_response(conn, 422)["errors"]) == ["findings[0].line"]
      refute conn.resp_body =~ "4242"
      refute conn.resp_body =~ "SENTINEL"
    end

    assert code_reviews(ctx.sk_conn, ctx.slug, ctx.number) == []
  end

  defp swap(json, from, to), do: String.replace(json, from, to, global: false)
end
