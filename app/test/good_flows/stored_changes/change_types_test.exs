defmodule GoodFlows.StoredChanges.ChangeTypesTest do
  # The shared change type cases (test/support/fixtures/change_types), which
  # the goodflows CLI can keep a byte-identical copy of.
  use ExUnit.Case, async: true

  alias GoodFlows.StoredChanges.{Push, Validator}

  @dir Path.expand("../../support/fixtures/change_types", __DIR__)
  @manifest_path Path.join(@dir, "manifest.json")
  @external_resource @manifest_path

  @cases (for entry <- @manifest_path |> File.read!() |> Jason.decode!() |> Map.fetch!("cases") do
            path = Path.join(@dir, entry["file"])
            @external_resource path
            {entry, File.read!(path)}
          end)

  test "the manifest lists every case file with its digest" do
    assert Enum.map(@cases, fn {entry, _text} -> entry["file"] end) ==
             @dir
             |> Path.join("cases/*.json")
             |> Path.wildcard()
             |> Enum.map(&Path.relative_to(&1, @dir))

    for {entry, text} <- @cases do
      assert :sha256 |> :crypto.hash(text) |> Base.encode16(case: :lower) == entry["sha256"],
             entry["id"]
    end
  end

  for {_entry, text} <- @cases, kase = Jason.decode!(text) do
    @kase kase
    test "#{kase["id"]}: #{kase["title"]}" do
      %{errors: errors, warnings: warnings} =
        Validator.check(%{
          id: @kase["change_id"],
          files: @kase["files"],
          artifacts: [],
          specs: %{},
          dependencies: %{}
        })

      assert {errors == [], paths(errors), paths(warnings)} ==
               {@kase["valid"], @kase["error_paths"], @kase["warning_paths"]},
             inspect({errors, warnings})

      body = %{
        "files" => @kase["files"],
        "source" => %{"commit" => nil, "branch" => nil, "dirty" => false},
        "base_version" => 0
      }

      assert {:ok, %{type: type}} = Push.validate(body, @kase["change_id"])
      assert type == @kase["type"]
    end
  end

  defp paths(problems), do: problems |> Enum.map(&elem(&1, 0)) |> Enum.uniq() |> Enum.sort()
end
