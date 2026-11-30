defmodule GoodFlows.StoredChanges.Artifacts do
  @moduledoc """
  The artifact rules of a stored change push (the `change-artifacts`
  capability): the `artifacts` declarations and the citations of
  `qa-scenarios.md`.

  Each declaration has exactly `path`, `size`, `content_type` and
  `sha256`. `path` is under `artifacts/`, every segment matching
  `[A-Za-z0-9][A-Za-z0-9._-]*`, at most 512 bytes, and no two paths are
  equal ignoring ASCII case; `size` is 1 to 52,428,800; `content_type` is
  a `type/subtype` media type of at most 255 bytes; `sha256` is 64
  lowercase hex characters; at most 200 declarations; and one digest is
  not declared with two sizes.

  A citation (design D22) is every token of the text after the front
  matter, code fences included, that starts with `artifacts/` and
  contains `#sha256=`, a token being a maximal run of characters other
  than whitespace and ``()[]<>`"'``. It must read
  `artifacts/<path>#sha256=<64 lowercase hex>` and name an artifact the
  push declares with that path and SHA-256.

  Errors are `{key, message}`: an entry is keyed `artifacts.<path>` (or
  `artifacts[<index>]` when it has no string path), a citation
  `files.qa-scenarios.md`.
  """

  @segment "[A-Za-z0-9][A-Za-z0-9._-]*"
  @path Regex.compile!("\\Aartifacts(?:/#{@segment})+\\z")
  @citation Regex.compile!("\\A(artifacts(?:/#{@segment})+)#sha256=([0-9a-f]{64})\\z")
  @token ~r/[^\s()\[\]<>`"']+/u
  @sha256 ~r/\A[0-9a-f]{64}\z/
  @media_type ~r/\A[A-Za-z0-9!#$&^_.+-]+\/[A-Za-z0-9!#$&^_.+-]+\z/
  @fields ~w(path size content_type sha256)
  @max_artifacts 200
  @max_bytes 52_428_800
  @max_path_bytes 512
  @max_content_type_bytes 255
  @scenarios_key "files.qa-scenarios.md"

  @typedoc "A validated artifact declaration."
  @type t :: %{
          path: String.t(),
          size: pos_integer(),
          content_type: String.t(),
          sha256: String.t()
        }

  @doc "The most artifacts a push may declare."
  @spec max_artifacts() :: pos_integer()
  def max_artifacts, do: @max_artifacts

  @doc "The largest artifact `size` in bytes."
  @spec max_bytes() :: pos_integer()
  def max_bytes, do: @max_bytes

  @doc "The errors of a push's `artifacts` value, `[]` when it is valid."
  @spec errors(term()) :: [{String.t(), String.t()}]
  def errors(artifacts) when is_list(artifacts) and length(artifacts) > @max_artifacts do
    [
      {"artifacts",
       "must declare at most #{@max_artifacts} artifacts; this push declares #{length(artifacts)}"}
    ]
  end

  def errors(artifacts) when is_list(artifacts) do
    entry_errors =
      artifacts |> Enum.with_index() |> Enum.flat_map(fn {entry, i} -> entry_errors(entry, i) end)

    if entry_errors == [], do: pair_errors(artifacts), else: entry_errors
  end

  def errors(_artifacts),
    do: [{"artifacts", "must be a list of {path, size, content_type, sha256} declarations"}]

  @doc "Normalizes valid declarations, sorted by path."
  @spec normalize([map()]) :: [t()]
  def normalize(artifacts) do
    artifacts
    |> Enum.map(fn entry ->
      %{
        path: entry["path"],
        size: entry["size"],
        content_type: entry["content_type"],
        sha256: entry["sha256"]
      }
    end)
    |> Enum.sort_by(& &1.path)
  end

  defp entry_errors(entry, index) when is_map(entry) do
    key = entry_key(entry, index)
    keys = Map.keys(entry)

    shape =
      cond do
        Enum.any?(keys, &(&1 not in @fields)) ->
          ["must have only path, size, content_type and sha256"]

        (missing = @fields -- keys) != [] ->
          Enum.map(missing, &"#{&1} is required")

        true ->
          []
      end

    messages = shape ++ Enum.flat_map(@fields, &field_error(&1, Map.fetch(entry, &1)))
    for message <- Enum.uniq(messages), do: {key, message}
  end

  defp entry_errors(_entry, index),
    do: [
      {"artifacts[#{index}]", "must be an object with path, size, content_type and sha256"}
    ]

  defp field_error(_field, :error), do: []

  defp field_error("path", {:ok, path}) when is_binary(path) do
    cond do
      byte_size(path) > @max_path_bytes ->
        ["path is longer than #{@max_path_bytes} bytes"]

      Regex.match?(@path, path) ->
        []

      true ->
        [
          "path must be under artifacts/ with every segment matching #{@segment}; " <>
            "rename the file in the change's artifacts/ folder"
        ]
    end
  end

  defp field_error("path", {:ok, _path}), do: ["path must be a string"]

  defp field_error("size", {:ok, size}) when is_integer(size) and size in 1..@max_bytes, do: []

  defp field_error("size", {:ok, _size}),
    do: ["size must be an integer from 1 to #{@max_bytes} bytes"]

  defp field_error("content_type", {:ok, type}) when is_binary(type) do
    if byte_size(type) <= @max_content_type_bytes and Regex.match?(@media_type, type),
      do: [],
      else: [
        "content_type must be a type/subtype media type of at most " <>
          "#{@max_content_type_bytes} bytes, such as image/png"
      ]
  end

  defp field_error("content_type", {:ok, _type}),
    do: ["content_type must be a type/subtype media type, such as image/png"]

  defp field_error("sha256", {:ok, sha256}) when is_binary(sha256) do
    if Regex.match?(@sha256, sha256),
      do: [],
      else: ["sha256 must be 64 lowercase hex characters, the SHA-256 of the file's bytes"]
  end

  defp field_error("sha256", {:ok, _sha256}),
    do: ["sha256 must be 64 lowercase hex characters, the SHA-256 of the file's bytes"]

  defp entry_key(%{"path" => path}, _index) when is_binary(path) and byte_size(path) > 64,
    do: "artifacts." <> String.slice(path, 0, 64) <> "…"

  defp entry_key(%{"path" => path}, _index) when is_binary(path), do: "artifacts." <> path
  defp entry_key(_entry, index), do: "artifacts[#{index}]"

  # Paths repeated or equal ignoring ASCII case, and one digest with two sizes.
  defp pair_errors(artifacts) do
    {errors, _paths, _sizes} =
      Enum.reduce(artifacts, {[], %{}, %{}}, fn entry, {errors, paths, sizes} ->
        %{"path" => path, "sha256" => sha256, "size" => size} = entry
        folded = String.downcase(path, :ascii)

        path_error =
          case paths do
            %{^folded => ^path} ->
              "is declared twice; declare each artifact once"

            %{^folded => other} ->
              "differs from #{other} only by letter case, which a case-insensitive " <>
                "file system cannot hold; rename one of them"

            _none ->
              nil
          end

        size_error =
          case sizes do
            %{^sha256 => {other_size, other}} when other_size != size ->
              "declares sha256 #{sha256} with size #{size}, but #{other} declares it " <>
                "with size #{other_size}; one SHA-256 has one size"

            _same ->
              nil
          end

        new =
          for message <- [path_error, size_error], message, do: {"artifacts." <> path, message}

        {errors ++ new, Map.put_new(paths, folded, path),
         Map.put_new(sizes, sha256, {size, path})}
      end)

    errors
  end

  @doc """
  The citation errors of `qa-scenarios.md`'s text against the push's
  valid declarations, `[]` when every citation names a declared artifact
  with its SHA-256 (or the file is absent).
  """
  @spec citation_errors(String.t() | nil, [map()]) :: [{String.t(), String.t()}]
  def citation_errors(nil, _artifacts), do: []

  def citation_errors(text, artifacts) when is_binary(text) do
    declared = Map.new(artifacts, &{&1["path"], &1["sha256"]})

    text
    |> body()
    |> citations()
    |> Enum.flat_map(&citation_error(&1, declared))
    |> Enum.map(&{@scenarios_key, &1})
  end

  @doc "Every citation token in the text after `text`'s front matter, in order, without repeats."
  @spec citations(String.t()) :: [String.t()]
  def citations(body) do
    @token
    |> Regex.scan(body)
    |> Enum.map(&hd/1)
    |> Enum.filter(&(String.starts_with?(&1, "artifacts/") and String.contains?(&1, "#sha256=")))
    |> Enum.uniq()
  end

  defp citation_error(citation, declared) do
    case Regex.run(@citation, citation, capture: :all_but_first) do
      [path, sha256] ->
        case Map.fetch(declared, path) do
          {:ok, ^sha256} ->
            []

          {:ok, other} ->
            [
              "cites #{citation}, but this push declares #{path} with sha256 #{other}; " <>
                "cite the artifact's current SHA-256 and have the intent set approved again"
            ]

          :error ->
            [
              "cites #{citation}, but this push declares no artifact #{path}; add the file " <>
                "under the change's artifacts/ folder or fix the citation"
            ]
        end

      nil ->
        [
          "cites #{citation}, which is not artifacts/<path>#sha256=<64 lowercase hex> " <>
            "with every path segment matching #{@segment}; fix the citation"
        ]
    end
  end

  # The text after the front matter: after the second `---` line when the
  # file starts with one, else the whole text.
  defp body(text) do
    case String.split(text, "\n") do
      [first | rest] ->
        if delimiter?(first), do: after_front_matter(rest, text), else: text
    end
  end

  defp after_front_matter([], text), do: text

  defp after_front_matter([line | rest], text) do
    if delimiter?(line), do: Enum.join(rest, "\n"), else: after_front_matter(rest, text)
  end

  defp delimiter?(line), do: String.trim_trailing(line, "\r") == "---"
end
