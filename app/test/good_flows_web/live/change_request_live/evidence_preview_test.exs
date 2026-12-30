defmodule GoodFlowsWeb.ChangeRequestLive.EvidencePreviewTest do
  use ExUnit.Case, async: true

  alias GoodFlowsWeb.ChangeRequestLive.EvidencePreview

  defp kind(path, type, expired \\ false),
    do:
      EvidencePreview.kind(%{id: "a", path: path, content_type: type, size: 1, expired: expired})

  test "the content type decides, and an unnamed type goes by a text extension" do
    types =
      ~w(text/plain text/html application/ld+json application/atom+xml application/openapi+yaml) ++
        Enum.map(
          ~w(json jsonl x-jsonlines x-ndjson xml yaml x-yaml toml sql x-sh javascript typescript),
          &"application/#{&1}"
        ) ++ ["Text/Plain; charset=utf-8"]

    for type <- types, do: assert({type, kind("a.bin", type)} == {type, :text})

    extensions =
      ~w(txt log out err md markdown html htm css csv tsv json jsonl ndjson har xml yaml yml toml
         ini conf diff patch sql sh js jsx ts tsx ex exs py rb go rs JSON)

    for ext <- extensions,
        do: assert({ext, kind("a.#{ext}", "application/octet-stream")} == {ext, :text})

    assert kind("a.svg", "image/svg+xml") == :image
    assert kind("a.txt", "image/png") == :image
    assert kind("a.txt", "video/mp4") == :video

    for {name, type} <- [
          {"a.txt", "application/zip"},
          {"a.pdf", "application/pdf"},
          {"a.png", "application/octet-stream"},
          {"a", "application/octet-stream"}
        ],
        do: assert({name, kind(name, type)} == {name, nil})

    assert kind("a.txt", "text/plain", true) == nil
  end
end
