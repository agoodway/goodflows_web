defmodule GoodFlowsWeb.ChangeRequestLive.EvidencePreview do
  @moduledoc """
  Which verify run evidence the change request page can show in the
  browser, and the text it shows for a text file.
  """

  alias GoodFlows.Projects.Project
  alias GoodFlows.VerifyRuns

  @max_kib 256
  @max_bytes @max_kib * 1_024
  @max_indented_bytes 1_048_576

  @text_types ~w(application/json application/jsonl application/x-jsonlines application/x-ndjson
                 application/xml application/yaml application/x-yaml application/toml
                 application/sql application/x-sh application/javascript application/typescript)

  # A client may upload these as application/octet-stream, as the goodflows
  # CLI does for the types it does not know.
  @text_extensions ~w(.txt .log .out .err .md .markdown .html .htm .css .csv .tsv .json .jsonl
                      .ndjson .har .xml .yaml .yml .toml .ini .conf .diff .patch .sql .sh .js .jsx
                      .ts .tsx .ex .exs .py .rb .go .rs)

  @untyped ["", "application/octet-stream"]

  @doc "How an evidence artifact shows in the browser; nil when it cannot."
  @spec kind(VerifyRuns.evidence()) :: :image | :video | :text | nil
  def kind(%{expired: true}), do: nil

  def kind(artifact) do
    type = media_type(artifact)

    cond do
      String.starts_with?(type, "image/") -> :image
      String.starts_with?(type, "video/") -> :video
      String.starts_with?(type, "text/") or type in @text_types -> :text
      String.ends_with?(type, ["+json", "+xml", "+yaml"]) -> :text
      type in @untyped and extension(artifact.path) in @text_extensions -> :text
      true -> nil
    end
  end

  @doc """
  The start of a text artifact, at most `limit_label/0` of it. A whole JSON
  file is indented, with its keys in their own order, unless that would take
  more than 1 MiB: nesting makes the indented text grow quadratically. Bytes
  that are not UTF-8 are replaced, except a character the limit cuts in two,
  which is left out. A file with a NUL byte is `{:error, :binary}`.
  """
  @spec text(Project.t(), String.t(), VerifyRuns.evidence()) ::
          {:ok, %{text: String.t(), truncated: boolean()}} | {:error, term()}
  def text(project, run_id, artifact) do
    with {:ok, bytes} <- VerifyRuns.read_artifact(project, run_id, artifact.id, @max_bytes),
         :ok <- check_text(bytes) do
      truncated = (artifact.size || 0) > @max_bytes
      bytes = if truncated, do: drop_cut_character(bytes), else: bytes
      {:ok, %{text: format(bytes, json?(artifact) and not truncated), truncated: truncated}}
    end
  end

  @doc "The most of a text file a preview shows, in words."
  @spec limit_label() :: String.t()
  def limit_label, do: "#{@max_kib} KB"

  defp check_text(bytes),
    do: if(String.contains?(bytes, <<0>>), do: {:error, :binary}, else: :ok)

  defp format(bytes, true) do
    if indents_within?(bytes, 0, @max_indented_bytes) and
         match?({:ok, _json}, Jason.decode(bytes, floats: :decimals)),
       do: Jason.Formatter.pretty_print(bytes),
       else: format(bytes, false)
  end

  defp format(bytes, false), do: String.replace_invalid(bytes)

  defp drop_cut_character(bytes) do
    size = byte_size(bytes)

    cut =
      Enum.find(1..min(3, size)//1, 0, fn n ->
        tail = binary_part(bytes, size - n, n)
        match?({:incomplete, [], _rest}, :unicode.characters_to_list(tail))
      end)

    binary_part(bytes, 0, size - cut)
  end

  # Whether indented JSON takes at most `left` bytes, found without building
  # the text: a comma, and a bracket around a value, starts an indented line.
  defp indents_within?(_json, _depth, left) when left < 0, do: false
  defp indents_within?(<<>>, _depth, _left), do: true

  defp indents_within?(<<?", rest::binary>>, depth, left),
    do: skip_string(rest, depth, left - 1)

  defp indents_within?(<<c, rest::binary>>, depth, left) when c in ~c" \t\r\n",
    do: indents_within?(rest, depth, left)

  defp indents_within?(<<c, rest::binary>>, depth, left) when c in ~c"[{" do
    case String.trim_leading(rest) do
      <<c, rest::binary>> when c in ~c"]}" -> indents_within?(rest, depth, left - 2)
      rest -> indents_within?(rest, depth + 1, left - 2 * depth - 4)
    end
  end

  defp indents_within?(<<c, rest::binary>>, depth, left) when c in ~c"]}",
    do: indents_within?(rest, max(depth - 1, 0), left - 2 * depth)

  defp indents_within?(<<?,, rest::binary>>, depth, left),
    do: indents_within?(rest, depth, left - 2 * depth - 2)

  # A colon gets a space after it.
  defp indents_within?(<<?:, rest::binary>>, depth, left),
    do: indents_within?(rest, depth, left - 2)

  defp indents_within?(<<_c, rest::binary>>, depth, left),
    do: indents_within?(rest, depth, left - 1)

  defp skip_string(<<?\\, _c, rest::binary>>, depth, left), do: skip_string(rest, depth, left - 2)
  defp skip_string(<<?", rest::binary>>, depth, left), do: indents_within?(rest, depth, left - 1)
  defp skip_string(<<_c, rest::binary>>, depth, left), do: skip_string(rest, depth, left - 1)
  defp skip_string(<<>>, _depth, _left), do: true

  defp json?(artifact) do
    type = media_type(artifact)

    type in ["application/json", "text/json"] or String.ends_with?(type, "+json") or
      (type in @untyped and extension(artifact.path) == ".json")
  end

  defp media_type(artifact) do
    (artifact.content_type || "")
    |> String.split(";")
    |> hd()
    |> String.trim()
    |> String.downcase()
  end

  defp extension(path), do: (path || "") |> Path.extname() |> String.downcase()
end
