defmodule GoodFlowsWeb.Api.V1.StoredChangeValidationSpeedTest do
  # add-server-change-validation scenario 12. The timings run after the
  # async tests (async: false), so other tests do not share the machine.
  use GoodFlowsWeb.ConnCase, async: false

  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.SpryFixtures

  alias GoodFlows.ChangeValidationFixture, as: Fixture
  alias GoodFlows.Repo
  alias GoodFlows.StoredChanges.Change

  setup :api_setup

  setup ctx, do: %{project: project_fixture(ctx.account)}

  defp api(ctx, suffix), do: "/api/v1/projects/#{ctx.project.slug}#{suffix}"

  defp upload(ctx, specs \\ Fixture.specs(), commit \\ Fixture.commit()) do
    ctx.sk_conn
    |> put_json(api(ctx, "/specs"), %{
      "commit" => commit,
      "files" => specs,
      "archived" => ["add-stored-changes"]
    })
  end

  defp create(ctx, id),
    do: ctx.sk_conn |> post_json(api(ctx, "/changes"), %{"id" => id, "title" => id})

  defp latest(ctx, id) do
    case Repo.get_by(Change, project_id: ctx.project.id, change_id: id) do
      %Change{latest_version: n} -> n || 0
      nil -> 0
    end
  end

  defp push_files(ctx, id, files, extra \\ %{}) do
    if latest(ctx, id) == 0, do: create(ctx, id)
    body = Map.merge(Fixture.push_body(files, latest(ctx, id)), extra)
    ctx.sk_conn |> post_json(api(ctx, "/changes/#{id}/versions"), body)
  end

  defp small_change(id, opts) do
    depends_on = Keyword.get(opts, :depends_on, [])
    op = Keyword.get(opts, :op, "ADDED")
    name = Keyword.get(opts, :name, "Base rule")
    text = Keyword.get(opts, :text, "The server SHALL keep the base rule.")

    %{
      "change.md" => """
      ---
      format: goodflows-change/2
      id: #{id}
      size: small
      door: two_way
      capabilities: [stored-changes]
      depends_on: [#{Enum.join(depends_on, ", ")}]
      goals: [{id: G1, text: A goal}]
      non_goals: []
      anti_goals: []
      decisions: []
      left_to_builder: [Everything else]
      ---

      ## Why

      Because.
      """,
      "specs/stored-changes/spec.md" => """
      ## #{op} Requirements

      ### Requirement: #{name}
      Refs: G1
      #{text}
      """,
      "qa-scenarios.md" => """
      ---
      format: qa-scenarios/2
      source: intent
      change: "#{id}"
      specs: uncommitted
      review: null
      scenarios:
        - id: 1
          name: "It works"
          priority: must
          covers:
            - capability: "stored-changes"
              requirement: "#{name}"
              implied: true
      ---

      ## Scenarios

      ### 1. It works (Must)

      Steps.
      """
    }
  end

  describe "scenario 12: validation stays fast" do
    @describetag :performance

    test "the fixture change pushes in under 200 ms median of 5", ctx do
      upload(ctx) |> json_response(201)

      times =
        for n <- 1..5 do
          files = Fixture.change("fast-one", {:replace, "change.md", "## Why", "## Why #{n}"})
          {micros, conn} = :timer.tc(fn -> push_files(ctx, "fast-one", files) end)
          assert json_response(conn, 201)["data"]["validation"]["valid"]
          div(micros, 1000)
        end

      assert Enum.at(Enum.sort(times), 2) < 200, inspect(times)
    end

    test "a change at the push limits against a snapshot at its limits validates in 2 s", ctx do
      files = files_at_limits(ctx)
      {micros, conn} = :timer.tc(fn -> push_files(ctx, "big-one", files) end)
      assert micros < 2_000_000
      assert_valid_push(conn)
    end
  end

  @tag :slow
  test "a change at the push limits validates against a snapshot at its limits", ctx do
    files = files_at_limits(ctx)
    assert_valid_push(push_files(ctx, "big-one", files))
  end

  defp files_at_limits(ctx) do
    filler = String.duplicate("Text SHALL be long enough to fill the snapshot.\n", 340)

    specs =
      Map.new(1..500, fn n ->
        {"goodflows/specs/cap-#{n}/spec.md",
         "# cap-#{n}\n\n## Requirements\n\n### Requirement: Rule #{n}\n" <> filler}
      end)

    assert specs |> Map.values() |> Enum.map(&byte_size/1) |> Enum.sum() < 8_388_608
    upload(ctx, specs, "1234567") |> json_response(201)

    capabilities = Enum.map(1..98, &"cap-#{&1}")
    delta_filler = String.duplicate("The rule SHALL hold in every case here.\n", 500)

    deltas =
      Map.new(capabilities, fn cap ->
        n = String.replace_prefix(cap, "cap-", "")

        {"specs/#{cap}/spec.md",
         "## MODIFIED Requirements\n\n### Requirement: Rule #{n}\nRefs: G1\n" <> delta_filler}
      end)

    base = small_change("big-one", [])

    covers =
      Enum.map_join(capabilities, "", fn cap ->
        n = String.replace_prefix(cap, "cap-", "")
        "      - {capability: \"#{cap}\", requirement: \"Rule #{n}\", implied: true}\n"
      end)

    files =
      deltas
      |> Map.put(
        "change.md",
        String.replace(
          base["change.md"],
          "capabilities: [stored-changes]",
          "capabilities: [#{Enum.join(capabilities, ", ")}]"
        )
      )
      |> Map.put(
        "qa-scenarios.md",
        String.replace(
          base["qa-scenarios.md"],
          ~r/      - capability: "stored-changes"\n.*\n.*\n/,
          covers
        )
      )

    assert map_size(files) == 100
    assert files |> Map.values() |> Enum.map(&byte_size/1) |> Enum.sum() < 2_097_152
    files
  end

  defp assert_valid_push(conn) do
    validation = json_response(conn, 201)["data"]["validation"]
    refute Enum.any?(validation["errors"], &(&1["message"] =~ "could not finish"))
    assert validation["valid"], inspect(Enum.take(validation["errors"], 3))
  end
end
