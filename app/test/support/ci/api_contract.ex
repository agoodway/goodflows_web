defmodule GoodFlows.CI.ApiContract do
  @moduledoc """
  What a client can depend on in an OpenAPI document: its routes and fields,
  without the wording.

  Descriptions, summaries, examples, tags, titles, operation ids, server
  addresses and the `info` object are left out. Schema names are too: every
  `$ref` is replaced by what it names. Lists whose order has no meaning are
  sorted. Everything else stays, such as types, formats, limits, enum values,
  required fields and response statuses.
  """

  # Left out of every OpenAPI object. A field named "title" or "tags" is a key
  # of a `properties` map, not of an object, so it stays.
  @wording ~w(description summary example examples tags title operationId servers)

  # How to read the members of each kind of object. `{:one, kind}` is an object
  # of that kind, `{:map, kind}` an object of them by name, `{:set, kind}` a
  # list whose order has no meaning. A member not named here is kept as it is.
  @members %{
    path_item:
      Map.new(~w(get put post delete options head patch trace), &{&1, {:one, :operation}})
      |> Map.put("parameters", {:set, :parameter}),
    operation: %{
      "parameters" => {:set, :parameter},
      "requestBody" => {:one, :body},
      "responses" => {:map, :body},
      "callbacks" => {:map, :callback},
      "security" => {:set, :security}
    },
    # A request body or a response.
    body: %{
      "content" => {:map, :media_type},
      "headers" => {:map, :parameter},
      "links" => {:map, :link}
    },
    # A parameter or a header.
    parameter: %{"schema" => {:one, :schema}, "content" => {:map, :media_type}},
    media_type: %{"schema" => {:one, :schema}, "encoding" => {:map, :encoding}},
    encoding: %{"headers" => {:map, :parameter}},
    link: %{},
    security_scheme: %{},
    schema: %{
      "properties" => {:map, :schema},
      "patternProperties" => {:map, :schema},
      "additionalProperties" => {:one, :schema},
      "items" => {:one, :schema},
      "not" => {:one, :schema},
      "oneOf" => {:set, :schema},
      "anyOf" => {:set, :schema},
      "allOf" => {:set, :schema},
      "discriminator" => {:one, :discriminator},
      "required" => {:set, :value},
      "enum" => {:set, :value},
      "type" => {:set, :value}
    },
    discriminator: %{"mapping" => {:map, :mapping_target}}
  }

  @doc """
  The contract of decoded OpenAPI JSON. Two documents with equal contracts
  differ in wording only.
  """
  @spec new(map()) :: map()
  def new(document) do
    # Where a `$ref` is being expanded, by name, so a recursive schema ends in
    # how many levels up it repeats instead of in its name.
    at = %{document: document, depth: 0, expanding: %{}}

    %{
      "paths" => read({:map, :path_item}, document["paths"] || %{}, at),
      "security" => read({:set, :security}, document["security"] || [], at),
      "security schemes" =>
        read({:map, :security_scheme}, component(document, "securitySchemes"), at),
      "other schemas" => other_schemas(document, at)
    }
  end

  @doc "Where two contracts differ, as readable places in the document."
  @spec differences(map(), map()) :: [String.t()]
  def differences(old, new), do: differences(old, new, [])

  defp differences(same, same, _place), do: []

  defp differences(%{} = old, %{} = new, place) do
    keys = Enum.uniq(Map.keys(old) ++ Map.keys(new))

    keys
    |> Enum.sort()
    |> Enum.flat_map(fn key ->
      case {old, new} do
        {%{^key => a}, %{^key => b}} -> differences(a, b, [key | place])
        {%{^key => _}, _} -> [place([key | place]) <> " removed"]
        _ -> [place([key | place]) <> " added"]
      end
    end)
  end

  defp differences(_old, _new, place), do: [place(place) <> " changed"]

  defp place(keys), do: keys |> Enum.reverse() |> Enum.join(" > ")

  defp read({:one, kind}, value, at), do: object(kind, value, deeper(at))

  defp read({:map, kind}, %{} = values, at) do
    at = deeper(at)
    Map.new(values, fn {name, value} -> {name, object(kind, value, deeper(at))} end)
  end

  defp read({:set, kind}, values, at) when is_list(values) do
    at = deeper(at)
    values |> Enum.map(&object(kind, &1, deeper(at))) |> Enum.sort()
  end

  # `type` may be one value instead of a list.
  defp read(_shape, value, _at), do: value

  defp object(:value, value, _at), do: value
  defp object(:security, schemes, _at), do: Map.new(schemes, fn {k, v} -> {k, Enum.sort(v)} end)
  defp object(:callback, value, at), do: read({:map, :path_item}, value, at)
  defp object(:mapping_target, "#/" <> _ = ref, at), do: expand(:schema, ref, at)
  defp object(kind, %{"$ref" => ref}, at) when is_binary(ref), do: expand(kind, ref, at)

  defp object(kind, %{} = value, at) do
    for {key, member} <- value, key not in @wording, into: %{} do
      case @members[kind] do
        %{^key => shape} -> {key, read(shape, member, at)}
        _members -> {key, member}
      end
    end
  end

  # `additionalProperties: false`, or a mapping target that is not a `$ref`.
  defp object(_kind, value, _at), do: value

  defp expand(kind, ref, at) do
    case at.expanding do
      %{^ref => depth} -> %{"repeats, levels up" => at.depth - depth}
      _ -> object(kind, resolve(at.document, ref), put_in(at.expanding[ref], at.depth))
    end
  end

  defp resolve(document, "#/" <> pointer = ref) do
    keys = for key <- String.split(pointer, "/"), do: unescape(key)
    get_in(document, keys) || raise ArgumentError, "#{ref} names nothing in the OpenAPI document"
  end

  defp unescape(key), do: key |> String.replace("~1", "/") |> String.replace("~0", "~")

  defp deeper(at), do: %{at | depth: at.depth + 1}

  defp component(document, kind), do: get_in(document, ["components", kind]) || %{}

  # Schemas no route uses, such as a webhook delivery, are part of the API too.
  # One that only another of them uses is already inside that one.
  defp other_schemas(document, at) do
    used = reachable(document, document["paths"])
    schemas = component(document, "schemas")
    reach = for {name, schema} <- schemas, into: %{}, do: {ref(name), reachable(document, schema)}
    unused = for {name, _schema} <- schemas, ref(name) not in used, do: ref(name)

    unused
    |> Enum.reject(fn ref ->
      Enum.any?(unused, &(ref in reach[&1] and &1 not in reach[ref]))
    end)
    |> Enum.map(&expand(:schema, &1, at))
    |> Enum.sort()
  end

  defp ref(name), do: "#/components/schemas/" <> name

  defp reachable(document, value), do: reachable(document, value, [])

  defp reachable(document, value, seen) do
    Enum.reduce(refs(value), seen, fn ref, seen ->
      if ref in seen,
        do: seen,
        else: reachable(document, resolve(document, ref), [ref | seen])
    end)
  end

  defp refs(%{} = value), do: value |> Map.values() |> Enum.flat_map(&refs/1)
  defp refs(value) when is_list(value), do: Enum.flat_map(value, &refs/1)
  defp refs("#/components/" <> _ = ref), do: [ref]
  defp refs(_value), do: []
end
