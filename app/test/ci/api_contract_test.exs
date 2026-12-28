defmodule GoodFlows.CI.ApiContractTest do
  use GoodFlowsWeb.ConnCase, async: true

  alias GoodFlows.CI.ApiContract

  setup_all do
    document =
      build_conn() |> get(~p"/api/v1/openapi") |> json_response(200)

    %{document: document, contract: ApiContract.new(document)}
  end

  @me ["paths", "/api/v1/me", "get"]
  @me_data ["components", "schemas", "MeResponse", "properties", "data"]
  @projects ["paths", "/api/v1/projects", "get"]

  defp differences(ctx, document),
    do: ApiContract.differences(ctx.contract, ApiContract.new(document))

  # Every place that has `key` and reads as an OpenAPI object, not as a map
  # of fields or examples.
  defp rewrite(value, fun, parent \\ nil)

  defp rewrite(%{} = map, fun, parent) do
    map = if parent in ~w(properties example), do: map, else: fun.(map)
    Map.new(map, fn {k, v} -> {k, if(k == "example", do: v, else: rewrite(v, fun, k))} end)
  end

  defp rewrite(list, fun, parent) when is_list(list),
    do: Enum.map(list, &rewrite(&1, fun, parent))

  defp rewrite(value, _fun, _parent), do: value

  test "wording does not count", ctx do
    reworded =
      ctx.document
      |> rewrite(fn object ->
        for {key, value} <- object, into: %{} do
          if key in ~w(description summary title operationId) and is_binary(value),
            do: {key, value <> " reworded"},
            else: {key, value}
        end
      end)
      |> rewrite(&Map.drop(&1, ["example", "examples"]))
      |> put_in(["servers"], [%{"url" => "https://elsewhere.example"}])
      |> put_in(["info", "version"], "9.9.9")
      |> put_in(@me ++ ["tags"], ["Renamed"])

    refute reworded == ctx.document
    assert differences(ctx, reworded) == []
  end

  test "a schema's name does not count, nor does moving it in line", ctx do
    renamed =
      ctx.document
      |> Jason.encode!()
      |> String.replace("#/components/schemas/MeResponse\"", "#/components/schemas/Whoami\"")
      |> Jason.decode!()
      |> update_in(["components", "schemas"], fn schemas ->
        {schema, schemas} = Map.pop!(schemas, "MeResponse")
        Map.put(schemas, "Whoami", schema)
      end)

    assert differences(ctx, renamed) == []

    schema = @me ++ ["responses", "200", "content", "application/json", "schema"]
    in_line = get_in(ctx.document, ["components", "schemas", "MeResponse"])

    {_, moved} =
      ctx.document |> put_in(schema, in_line) |> pop_in(["components", "schemas", "MeResponse"])

    assert differences(ctx, moved) == []
  end

  test "the order of parameters, required fields and enum values does not count", ctx do
    reordered =
      rewrite(ctx.document, fn object ->
        for {key, value} <- object, into: %{} do
          if key in ~w(parameters required enum oneOf anyOf allOf) and is_list(value),
            do: {key, Enum.reverse(value)},
            else: {key, value}
        end
      end)

    refute reordered == ctx.document
    assert differences(ctx, reordered) == []
  end

  test "the order of security requirements, their scopes and types does not count", ctx do
    document = fn security, scopes, types ->
      ctx.document
      |> put_in(@me ++ ["security"], security.([%{"key" => []}, %{"oauth" => scopes}]))
      |> put_in(["security"], security.([%{"key" => []}, %{"oauth" => scopes}]))
      |> put_in(@me_data ++ ["properties", "role", "type"], types)
      |> ApiContract.new()
    end

    contract = document.(& &1, ["read", "write"], ["string", "null"])

    for {what, reordered} <- [
          {"security", document.(&Enum.reverse/1, ["read", "write"], ["string", "null"])},
          {"scopes", document.(& &1, ["write", "read"], ["string", "null"])},
          {"type", document.(& &1, ["read", "write"], ["null", "string"])}
        ] do
      assert ApiContract.differences(contract, reordered) == [], what
    end

    assert ApiContract.differences(contract, document.(& &1, ["read"], ["string"])) != []
  end

  test "a new optional field counts, and is named", ctx do
    changed = put_in(ctx.document, @me_data ++ ["properties", "nickname"], %{"type" => "string"})

    assert [difference] = differences(ctx, changed)
    assert difference =~ "/api/v1/me > get > responses > 200"
    assert difference =~ "nickname added"
  end

  test "a field named like a wording key counts", ctx do
    for name <- ~w(title description tags example) do
      changed = put_in(ctx.document, @me_data ++ ["properties", name], %{"type" => "string"})
      assert [_difference] = differences(ctx, changed), name
    end
  end

  test "every other part of a route or field counts", ctx do
    for {what, change} <- [
          {"a route", &pop_path(&1, ["paths", "/api/v1/me"])},
          {"a method", &put_in(&1, ["paths", "/api/v1/me", "put"], %{"responses" => %{}})},
          {"a response status", &put_in(&1, @me ++ ["responses", "418"], %{})},
          {"a parameter",
           &put_in(&1, @me ++ ["parameters"], [%{"name" => "verbose", "in" => "query"}])},
          {"whether a key is needed", &put_in(&1, @me ++ ["security"], [])},
          {"deprecation", &put_in(&1, @projects ++ ["deprecated"], true)},
          {"a required field", &update_in(&1, @me_data ++ ["required"], fn r -> tl(r) end)},
          {"a type", &put_in(&1, @me_data ++ ["properties", "role", "type"], "integer")},
          {"an enum value",
           &update_in(&1, @me_data ++ ["properties", "role", "enum"], fn e -> ["guest" | e] end)},
          {"a format",
           &put_in(&1, @me_data ++ ["properties", "user", "properties", "id", "format"], "uri")},
          {"a limit", &put_in(&1, @me_data ++ ["properties", "role", "maxLength"], 5)},
          {"nullability", &put_in(&1, @me_data ++ ["properties", "role", "nullable"], true)},
          {"extra fields", &put_in(&1, @me_data ++ ["additionalProperties"], false)},
          {"a default", &put_in(&1, @me_data ++ ["properties", "role", "default"], "member")},
          {"a schema no route uses",
           &put_in(
             &1,
             ["components", "schemas", "WebhookDelivery", "properties", "extra"],
             %{"type" => "string"}
           )}
        ] do
      assert differences(ctx, change.(ctx.document)) != [], what
    end
  end

  test "a recursive schema ends, and a change inside it counts" do
    document = fn name, type ->
      node = %{
        "properties" => %{
          "value" => %{"type" => type},
          "children" => %{"items" => %{"$ref" => "#/components/schemas/#{name}"}}
        }
      }

      schema = %{"$ref" => "#/components/schemas/#{name}"}
      response = %{"content" => %{"application/json" => %{"schema" => schema}}}

      %{
        "paths" => %{"/tree" => %{"get" => %{"responses" => %{"200" => response}}}},
        "components" => %{"schemas" => %{name => node}}
      }
    end

    contract = ApiContract.new(document.("Tree", "string"))

    assert contract == ApiContract.new(document.("Node", "string"))
    assert ApiContract.differences(contract, ApiContract.new(document.("Tree", "integer"))) != []
  end

  defp pop_path(document, path), do: document |> pop_in(path) |> elem(1)
end
