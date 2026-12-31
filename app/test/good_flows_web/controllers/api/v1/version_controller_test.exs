defmodule GoodFlowsWeb.Api.V1.VersionControllerTest do
  # GIT_SHA and BUILT_AT belong to the whole VM.
  use GoodFlowsWeb.ConnCase, async: false

  import GoodFlows.AccountsFixtures
  import GoodFlows.CacheFixtures
  import GoodFlows.SpryFixtures
  import OpenApiSpex.TestAssertions

  alias GoodFlows.Accounts
  alias GoodFlows.Caches.Keys
  alias GoodFlows.Repo

  @sha "71e3f4c2f13028bd22299e524d8179dd7a16ed6c"
  @unknown_build %{
    "version" => "1.14.0",
    "commit" => nil,
    "built_at" => nil,
    "minimum_cli_version" => "0.17.0"
  }

  setup do
    original = Map.new(["GIT_SHA", "BUILT_AT"], &{&1, System.get_env(&1)})
    put_build(nil, nil)
    on_exit(fn -> System.put_env(original) end)
  end

  defp put_build(sha, built_at), do: System.put_env(%{"GIT_SHA" => sha, "BUILT_AT" => built_at})

  defp data(conn) do
    conn = get(conn, ~p"/api/v1/version")
    assert get_resp_header(conn, "cache-control") == ["no-store"]
    body = json_response(conn, 200)
    assert_schema(body, "VersionResponse", GoodFlowsWeb.ApiSpec.spec())
    assert Map.keys(body) == ["data"]
    body["data"]
  end

  defp data(conn, authorization),
    do: conn |> put_req_header("authorization", authorization) |> data()

  test "names the server version and the minimum CLI without a key", %{conn: conn} do
    assert data(conn) == @unknown_build
  end

  test "answers the same whatever key the request carries", %{conn: conn} do
    account = account_fixture()
    account_user = account_user_fixture(account, user_fixture(), :owner)

    for type <- [:public, :private] do
      {key, token} = api_key_fixture(account_user, %{type: type})
      assert data(conn, "Bearer " <> token) == @unknown_build
      key |> Ecto.Changeset.change(expires_at: ~U[2020-01-01 00:00:00Z]) |> Repo.update!()
      assert data(conn, "Bearer " <> token) == @unknown_build
      {:ok, _key} = Accounts.revoke_api_key(key)
      assert data(conn, "Bearer " <> token) == @unknown_build
    end

    project = project_fixture(account)
    {cache_key, token} = cache_key_fixture(account, project)
    assert data(conn, "Bearer " <> token) == @unknown_build
    :ok = Keys.revoke(project, cache_key.id)
    assert data(conn, "Bearer " <> token) == @unknown_build

    assert data(conn, "Bearer sk_wrong") == @unknown_build
    assert data(conn, "Basic nonsense") == @unknown_build
  end

  test "an error response is not cached either", %{conn: conn} do
    {406, headers, _body} =
      assert_error_sent 406, fn ->
        conn |> put_req_header("accept", "text/html") |> get(~p"/api/v1/version")
      end

    assert {"cache-control", "no-store"} in headers
  end

  test "reports the build's commit, and its time in UTC", %{conn: conn} do
    put_build(@sha, "2026-12-27T10:00:00-05:00")

    assert %{"commit" => @sha, "built_at" => "2026-12-27T15:00:00Z"} = data(conn)
  end

  test "reports every RFC 3339 form of the build time", %{conn: conn} do
    for {given, reported} <- [
          {"2026-12-27T15:00:00Z", "2026-12-27T15:00:00Z"},
          {"2026-12-27t15:00:00z", "2026-12-27T15:00:00Z"},
          {"2026-12-27T15:00:00-00:00", "2026-12-27T15:00:00Z"},
          {"2026-12-27T23:30:00.250-05:00", "2026-12-28T04:30:00.250Z"}
        ] do
      put_build(@sha, given)
      assert data(conn)["built_at"] == reported, given
    end
  end

  test "a malformed value is null and leaves the other fields alone", %{conn: conn} do
    for sha <- ["", "main", String.upcase(@sha), String.slice(@sha, 0, 7), @sha <> "\n"] do
      put_build(sha, "2026-12-27T15:00:00Z")

      assert data(conn) == %{@unknown_build | "built_at" => "2026-12-27T15:00:00Z"},
             inspect(sha)
    end

    for built_at <- [
          "",
          "yesterday",
          "2026-12-27",
          "2026-12-27T15:00:00",
          "2026-12-27T15:00:00+05",
          "20261227T150000Z",
          "2026-13-27T15:00:00Z",
          "2026-12-27T15:00:00Z\n"
        ] do
      put_build(@sha, built_at)
      assert data(conn) == %{@unknown_build | "commit" => @sha}, inspect(built_at)
    end
  end

  describe "the OpenAPI document" do
    setup %{conn: conn} do
      doc = conn |> get(~p"/api/v1/openapi") |> json_response(200)
      %{doc: doc, operation: doc["paths"]["/api/v1/version"]["get"]}
    end

    test "has the version the route reports", %{conn: conn, doc: doc} do
      assert doc["info"]["version"] == "1.14.0"
      assert data(conn)["version"] == doc["info"]["version"]
    end

    test "shows the versions the server reports in its example", %{conn: conn, doc: doc} do
      example = doc["components"]["schemas"]["VersionResponse"]["example"]["data"]
      fields = ["version", "minimum_cli_version"]
      assert Map.take(example, fields) == Map.take(data(conn), fields)
    end

    test "describes the route and its fields, with no key required", ctx do
      assert ctx.operation["security"] == []

      assert ctx.operation["responses"]["200"]["content"]["application/json"]["schema"]["$ref"] ==
               "#/components/schemas/VersionResponse"

      data = ctx.doc["components"]["schemas"]["VersionResponse"]["properties"]["data"]
      fields = ~w(built_at commit minimum_cli_version version)
      assert Enum.sort(Map.keys(data["properties"])) == fields
      assert Enum.sort(data["required"]) == fields
      assert Enum.all?(data["properties"], fn {_name, field} -> field["description"] end)
      refute Map.has_key?(data, "additionalProperties")
    end

    test "says what the version covers and to ignore unknown fields", ctx do
      description = squish(ctx.operation["description"])
      assert description =~ "covers the HTTP API under `/api/v1` and not the MCP tools"
      assert description =~ "Ignore fields you do not recognize"
    end

    test "does not say that every endpoint needs a key", %{doc: doc} do
      description = squish(doc["info"]["description"])
      assert description =~ "`GET /api/v1/version` needs no API key"
      refute description =~ "Every endpoint requires"
    end

    defp squish(text), do: String.replace(text, ~r/\s+/, " ")
  end
end
