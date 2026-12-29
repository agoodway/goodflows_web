# accept-covering-scenarios-after-approval, qa-scenario-sets slice: the
# only-adds check on its own. Scenario numbers are qa-scenarios.md's.
defmodule GoodFlows.ScenarioSets.OnlyAddsTest do
  use ExUnit.Case, async: true

  alias GoodFlows.ScenarioSets.OnlyAdds

  @delta """
  ## ADDED Requirements

  ### Requirement: Export is audited
  Refs: D1
  Every export SHALL write an audit entry.

  #### Scenario: Audit entry written
  - **WHEN** a member exports a list
  - **THEN** an audit entry names the member

  ## REMOVED Requirements

  ### Requirement: Export is unlogged
  Refs: D1
  """

  @intro "\n# QA: add-x\n\nRun these on a project with exports.\n\n## Scenarios\n\n"
  @s1 "### 1. Export writes an audit entry (Must)\n\n1. Export a list.\n   - Expect: an audit entry.\n\n"
  @s2 "### 2. Export of an empty list (Should)\n\n1. Export an empty list.\n   - Expect: no error.\n"
  @s3 "### 3. Export of a deleted user (Must)\n\n1. Export a deleted user's list.\n   - Expect: an audit entry.\n"
  @s4 "### 4. Export of a renamed user (Could)\n\n1. Export a renamed user's list.\n   - Expect: an audit entry.\n"

  @audited [{"exports", "Export is audited", nil}]

  defp entry(id, name, priority, covers \\ nil) do
    head = ~s(  - id: #{id}\n    name: "#{name}"\n    priority: #{priority}\n)

    case covers do
      nil ->
        head

      covers ->
        head <> "    covers:\n" <> Enum.map_join(covers, &cover/1)
    end
  end

  defp cover({capability, requirement, scenario}) do
    ~s(      - capability: "#{capability}"\n        requirement: "#{requirement}"\n) <>
      if(scenario, do: ~s(        scenario: "#{scenario}"\n), else: "        implied: true\n")
  end

  defp e1(priority \\ "must"),
    do:
      entry(1, "Export writes an audit entry", priority, [
        {"exports", "Export is audited", "Audit entry written"}
      ])

  defp e2, do: entry(2, "Export of an empty list", "should")
  defp e3(covers \\ @audited), do: entry(3, "Export of a deleted user", "must", covers)
  defp e4, do: entry(4, "Export of a renamed user", "could", @audited)

  defp file(entries, body, specs \\ "uncommitted") do
    "---\nformat: qa-scenarios/2\nsource: intent\nchange: \"add-x\"\nspecs: #{specs}\n" <>
      "review: null\nscenarios:\n" <> Enum.join(entries) <> "---\n" <> body
  end

  defp f, do: file([e1(), e2()], @intro <> @s1 <> @s2)
  defp f3, do: file([e1(), e2(), e3()], @intro <> @s1 <> @s2 <> "\n" <> @s3)

  defp reference(qa \\ f()), do: %{"qa-scenarios.md" => qa, "specs/exports/spec.md" => @delta}

  defp check(content, files \\ reference()), do: OnlyAdds.check(content, files)

  describe "a file byte-equal to the reference" do
    test "only adds scenarios, with none added" do
      assert check(f()) == {:ok, []}
    end

    test "only adds scenarios even when the reference's sections cannot be split" do
      broken = file([e1(), e2()], @intro <> @s1)
      assert check(broken, reference(broken)) == {:ok, []}
    end
  end

  describe "added scenarios" do
    test "spec scenario: a scenario appended after the last approved one" do
      assert String.ends_with?(f(), "   - Expect: no error.\n")
      assert check(f3()) == {:ok, ["3"]}
    end

    test "scenario 7: a second addition is listed in the set's order" do
      f34 = file([e1(), e2(), e3(), e4()], @intro <> @s1 <> @s2 <> "\n" <> @s3 <> "\n" <> @s4)
      assert check(f34) == {:ok, ["3", "4"]}
    end

    test "a scenario inserted between two approved ones, listed first in the front matter" do
      inserted = file([e3(), e1(), e2()], @intro <> @s1 <> @s3 <> "\n" <> @s2)
      assert check(inserted) == {:ok, ["3"]}
    end

    test "blank lines and line endings around the added section do not matter" do
      crlf = String.replace(@s3, "\n", "\r\n")

      assert check(file([e1(), e2(), e3()], @intro <> @s1 <> @s2 <> "\n\n\n" <> crlf <> "\n")) ==
               {:ok, ["3"]}
    end

    test "re-quoting an approved front matter entry still qualifies" do
      requoted =
        String.replace(f3(), ~s(name: "Export of an empty list"), "name: Export of an empty list")

      assert requoted != f3()
      assert check(requoted) == {:ok, ["3"]}
    end

    test "an integer id written as a string still names the approved scenario" do
      quoted = String.replace(f3(), "  - id: 2\n", ~s(  - id: "2"\n))
      assert check(quoted) == {:ok, ["3"]}
    end
  end

  describe "scenario 4: a changed approved scenario or text outside the added ones" do
    test "a demoted approved scenario" do
      demoted =
        file(
          [e1("should"), e2(), e3()],
          @intro <>
            String.replace(@s1, "(Must)", "(Should)") <> @s2 <> "\n" <> @s3
        )

      assert check(demoted) == {:error, {:approved_scenario_changed, "1"}}
    end

    test "an extra sentence in the intro" do
      intro = String.replace(@intro, "exports.", "exports. Also check the logs.")

      assert check(file([e1(), e2(), e3()], intro <> @s1 <> @s2 <> "\n" <> @s3)) ==
               {:error, :text_changed}
    end

    test "a changed specs value" do
      changed = file([e1(), e2(), e3()], @intro <> @s1 <> @s2 <> "\n" <> @s3, "0123456789abcdef")
      assert check(changed) == {:error, :front_matter_changed}
    end

    test "a new group heading before the added scenario" do
      grouped = file([e1(), e2(), e3()], @intro <> @s1 <> @s2 <> "\n### Edge cases\n\n" <> @s3)
      assert check(grouped) == {:error, :text_changed}
    end

    test "an edited step of an approved scenario" do
      edited = String.replace(f3(), "Export a list.", "Export a long list.")
      assert check(edited) == {:error, {:approved_section_changed, "1"}}
    end

    test "a removed approved scenario" do
      removed = file([e1(), e3()], @intro <> @s1 <> @s3)
      assert check(removed) == {:error, {:approved_scenario_missing, "2"}}
    end

    test "reordered approved scenarios" do
      reordered = file([e2(), e1(), e3()], @intro <> @s1 <> @s2 <> "\n" <> @s3)
      assert check(reordered) == {:error, :approved_scenarios_reordered}
    end

    test "approved sections in another order" do
      moved = file([e1(), e2(), e3()], @intro <> @s2 <> "\n" <> @s1 <> @s3)
      refute match?({:ok, _added}, check(moved))
    end

    test "an added scenario with no section, or two" do
      assert check(file([e1(), e2(), e3()], @intro <> @s1 <> @s2)) ==
               {:error, {:sections_unsplittable, "3"}}

      assert check(file([e1(), e2(), e3()], @intro <> @s1 <> @s2 <> "\n" <> @s3 <> "\n" <> @s3)) ==
               {:error, {:sections_unsplittable, "3"}}
    end

    test "a reference whose approved scenario has no section takes only byte-equal files" do
      broken = file([e1(), e2()], @intro <> @s1)
      grown = file([e1(), e2(), e3()], @intro <> @s1 <> "\n" <> @s3)
      assert check(grown, reference(broken)) == {:error, :reference_unsplittable}
    end

    test "a file that is not an intent set" do
      assert check("# QA scenarios\n") == {:error, :not_an_intent_set}
    end

    test "a reference that is not an intent set" do
      assert check(f3(), reference("# QA scenarios\n")) == {:error, :reference_not_an_intent_set}
    end
  end

  describe "scenario 5: added scenarios must cover requirements of the reference's deltas" do
    test "an added scenario with no covers" do
      bare =
        file(
          [e1(), e2(), entry(3, "Export of a deleted user", "must")],
          @intro <> @s1 <> @s2 <> "\n" <> @s3
        )

      assert check(bare) == {:error, {:added_scenario_uncovered, "3"}}
    end

    test "a requirement no delta holds" do
      fast =
        file(
          [e1(), e2(), e3([{"exports", "Export is fast", nil}])],
          @intro <> @s1 <> @s2 <> "\n" <> @s3
        )

      assert check(fast) == {:error, {:added_scenario_uncovered, "3"}}
    end

    test "a capability with no delta" do
      other =
        file(
          [e1(), e2(), e3([{"imports", "Export is audited", nil}])],
          @intro <> @s1 <> @s2 <> "\n" <> @s3
        )

      assert check(other) == {:error, {:added_scenario_uncovered, "3"}}
    end

    test "a requirement the delta removes" do
      removed =
        file(
          [e1(), e2(), e3([{"exports", "Export is unlogged", nil}])],
          @intro <> @s1 <> @s2 <> "\n" <> @s3
        )

      assert check(removed) == {:error, {:added_scenario_uncovered, "3"}}
    end

    test "a spec scenario the requirement does not have, and one it has" do
      unknown =
        file(
          [e1(), e2(), e3([{"exports", "Export is audited", "Export is slow"}])],
          @intro <> @s1 <> @s2 <> "\n" <> @s3
        )

      assert check(unknown) == {:error, {:added_scenario_uncovered, "3"}}

      known =
        file(
          [e1(), e2(), e3([{"exports", "Export is audited", "Audit entry written"}])],
          @intro <> @s1 <> @s2 <> "\n" <> @s3
        )

      assert check(known) == {:ok, ["3"]}
    end

    test "one valid entry does not excuse another" do
      mixed =
        file(
          [
            e1(),
            e2(),
            e3([{"exports", "Export is audited", nil}, {"exports", "Export is fast", nil}])
          ],
          @intro <> @s1 <> @s2 <> "\n" <> @s3
        )

      assert check(mixed) == {:error, {:added_scenario_uncovered, "3"}}
    end
  end

  describe "scenario 6: an added scenario nested in an approved one" do
    test "does not qualify" do
      nested = "#### 3. Retry\n\n1. Retry the export.\n\n"
      body = @intro <> @s1 <> nested <> @s2
      assert check(file([e1(), e2(), e3()], body)) == {:error, {:added_scenario_nested, "3"}}
    end
  end

  describe "sections nested in other sections" do
    test "an approved section nested in an approved one is read with it" do
      nested_two = "#### 2. Export of an empty list (Should)\n\n1. Export an empty list.\n"
      r = file([e1(), e2()], @intro <> @s1 <> nested_two)
      n = file([e1(), e2(), e3()], @intro <> @s1 <> nested_two <> "\n" <> @s3)
      assert check(n, reference(r)) == {:ok, ["3"]}
    end

    test "an approved section nested in an added one does not qualify" do
      two = String.replace(@s2, "### 2.", "#### 2.") <> "\n"
      r = file([e1(), e2()], @intro <> two <> @s1)
      n = file([e1(), e2(), e3()], @intro <> @s3 <> "\n" <> two <> @s1)

      assert check(n, reference(r)) == {:error, :approved_sections_moved}
    end
  end
end
