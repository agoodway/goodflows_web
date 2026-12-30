defmodule GoodFlows.StoredChanges.ValidatorTest do
  # The fixtures of goodflows 0.15.0's `changes.rs` tests, ported to
  # goodflows-change/2 and to dependencies resolved against stored
  # changes, so the two validators agree rule by rule.
  use ExUnit.Case, async: true

  alias GoodFlows.StoredChanges.Validator

  @change """
  ---
  format: goodflows-change/2
  id: add-login
  size: small
  door: two_way
  capabilities: [auth]
  depends_on: []
  goals: [{id: G1, text: People sign in with email}]
  non_goals: []
  anti_goals: []
  decisions:
    - {id: D1, question: How long do sessions last?, answer: 30 days, by: user, why: matches the mobile app}
    - {id: D2, question: Where do failures go?, answer: back to the form, by: agent, why: simplest}
  left_to_builder: [The form's layout]
  ---

  ## Why

  Sign in.
  """

  @delta """
  ## ADDED Requirements

  ### Requirement: Sessions last 30 days
  Refs: D1, G1
  A session SHALL expire 30 days after sign in.

  #### Scenario: Day 31
  - **WHEN** a session is 31 days old
  - **THEN** the user signs in again

  ## MODIFIED Requirements

  ### Requirement: Sign out
  Refs: G1
  Signing out SHALL end every session of the user.

  ## REMOVED Requirements

  ### Requirement: Remember me
  Refs: D1

  ## RENAMED Requirements

  - FROM: `### Requirement: Login`
  - TO: `### Requirement: Sign in`
  """

  @spec_text """
  # auth Specification

  ## Purpose

  Auth.

  ## Requirements

  ### Requirement: Login
  People log in.

  ### Requirement: Sign out
  Signing out ends the session.

  ### Requirement: Remember me
  A checkbox.

  ## Notes

  Kept.
  """

  @set """
  ---
  format: qa-scenarios/2
  source: intent
  change: add-login
  specs: uncommitted
  scenarios:
    - id: 1
      name: Old sessions expire
      priority: must
      covers:
        - {capability: auth, requirement: Sessions last 30 days, scenario: Day 31}
    - id: 2
      name: Sign out ends sessions
      priority: must
      covers:
        - {capability: auth, requirement: Sign out, implied: true}
  ---

  # QA

  ## Scenarios

  ### 1. Old sessions expire (Must)

  steps

  ### 2. Sign out ends sessions (Must)

  steps
  """

  @passkeys """
  ---
  format: goodflows-change/2
  id: add-passkeys
  size: small
  door: two_way
  capabilities: [auth]
  depends_on: []
  goals: [{id: G1, text: Passkeys}]
  non_goals: []
  anti_goals: []
  decisions: []
  left_to_builder: [x]
  ---
  """

  defp input(opts \\ []) do
    files = %{
      "change.md" => @change,
      "specs/auth/spec.md" => @delta,
      "qa-scenarios.md" => @set
    }

    %{
      id: "add-login",
      files: Map.merge(files, Keyword.get(opts, :files, %{})),
      artifacts: Keyword.get(opts, :artifacts, []),
      specs: Keyword.get(opts, :specs, %{"goodflows/specs/auth/spec.md" => @spec_text}),
      dependencies: Keyword.get(opts, :dependencies, %{})
    }
  end

  defp edit(input, path, from, to) do
    text = Map.fetch!(input.files, path)
    assert text =~ from, from
    put_in(input.files[path], String.replace(text, from, to))
  end

  defp with_spec(input, from, to) do
    text = input.specs["goodflows/specs/auth/spec.md"]
    assert text =~ from
    put_in(input.specs["goodflows/specs/auth/spec.md"], String.replace(text, from, to))
  end

  defp has?(problems, path, text),
    do: Enum.any?(problems, fn {p, message} -> p == path and message =~ text end)

  defp errors(input), do: Validator.check(input).errors

  test "a valid change warns only about the uncited agent decision" do
    assert Validator.check(input()) == %{
             errors: [],
             warnings: [
               {"change.md",
                "decision D2 is cited by no requirement; it may decide something the builder " <>
                  "could; cite D2 on a requirement's Refs: line, or remove the decision"}
             ]
           }
  end

  defp with_links(yaml) do
    input()
    |> edit(
      "change.md",
      "left_to_builder: [The form's layout]\n",
      "left_to_builder: [The form's layout]\nlinks: #{yaml}\n"
    )
    |> errors()
    |> Enum.filter(fn {_path, message} -> message =~ "links" end)
  end

  test "well-formed links validate" do
    for yaml <- [
          ~s({tickets: ["GOO-291", "eng-7"], threads: ["https://ampcode.com/threads/T-3bb6cad7-8c04-413a-b23c-5fca67cd4f7b"]}),
          ~s({tickets: ["291"]}),
          "{tickets: [GOO-1]}"
        ] do
      assert with_links(yaml) == [], yaml
    end
  end

  test "malformed links are one error at the entry at fault" do
    for {yaml, at} <- [
          {"{tickets: [291]}", "links.tickets[0]"},
          {~s({tickets: ["007"]}), "links.tickets[0]"},
          {"{tickets: [true]}", "links.tickets[0]"},
          {"{tickets: [~]}", "links.tickets[0]"},
          {"", "links"},
          {"{}", "links"},
          {~s({tickets: ["GOO-1"], prs: [4]}), "links"},
          {"{tickets: []}", "links.tickets"},
          {~s({tickets: ["GOO-1", "goo-1"]}), "links.tickets[1]"},
          {~s({tickets: ["GOO 1"]}), "links.tickets[0]"},
          {"{threads: [7]}", "links.threads[0]"}
        ] do
      assert [{"change.md", message}] = with_links(yaml), yaml
      assert message =~ at, "#{yaml}: #{message}"
    end
  end

  test "link errors name what to write instead" do
    thread_form =
      "a thread is an https URL of at most 2,048 bytes with a host and a path and " <>
        "no user, query or fragment, such as https://ampcode.com/threads/T-1"

    ticket_form =
      "a ticket is 1 to 64 printable ASCII characters with no space or comma, such as GOO-291"

    long_url = "https://ampcode.com/threads/" <> String.duplicate("a", 2_048)

    for {yaml, message} <- [
          {~s({threads: ["http://ampcode.com/threads/T-1"]}),
           "links.threads[0] is invalid; " <> thread_form},
          {~s({threads: ["#{long_url}"]}), "links.threads[0] is too long; " <> thread_form},
          {~s({tickets: ["GOO 1"]}), "links.tickets[0] has invalid format; " <> ticket_form},
          {~s({tickets: ["GOO-1", ""]}), "links.tickets[1] can't be blank; " <> ticket_form},
          {~s({tickets: ["#{String.duplicate("A", 65)}"]}),
           "links.tickets[0] is too long; " <> ticket_form},
          {~s({tickets: ["GOO-1"], prs: [4]}),
           "links has an unknown field, prs; remove it; links has only threads and tickets"},
          {~s({tickets: ["GOO-1"], prs: [4], docs: [5]}),
           "links has unknown fields, docs, prs; remove them; links has only threads and tickets"}
        ] do
      assert with_links(yaml) == [{"change.md", message}], yaml
    end
  end

  test "front matter YAML errors name what to fix" do
    invalid = edit(input(), "change.md", "size: small\n", "size: [small\n")

    assert {"change.md", "the front matter is not valid YAML; fix the YAML between the --- lines"} in errors(
             invalid
           )

    repeated = edit(input(), "change.md", "size: small\n", "size: small\nsize: project\n")

    assert {"change.md",
            "the front matter has a duplicate key, size; keep one size and delete the others"} in errors(
             repeated
           )

    in_flow = edit(input(), "change.md", "goals: [{id: G1,", "goals: [{id: G1, id: G2,")

    assert {"change.md",
            "the front matter has a duplicate key, id; keep one id and delete the others"} in errors(
             in_flow
           )

    json = input(files: %{"verification.md" => ~s(---\n{"change": "a", "change": "b"}\n---\n)})

    assert {"verification.md",
            "the front matter has a duplicate key, change; keep one change and delete the others"} in errors(
             json
           )
  end

  test "traceability problems are errors" do
    assert has?(
             errors(edit(input(), "specs/auth/spec.md", "Refs: D1, G1\n", "Refs: G9\n")),
             "specs/auth/spec.md",
             "\"Sessions last 30 days\" cites unknown id G9; " <>
               "define G9 in change.md or fix the Refs: line"
           )

    assert {"specs/auth/spec.md",
            "requirement \"Remember me\" has no Refs: line naming the goals or decisions it " <>
              "comes from; add a Refs: line under its heading, such as Refs: G1, D2"} in errors(
             edit(input(), "specs/auth/spec.md", "Refs: D1\n\n", "\n")
           )

    uncited =
      input()
      |> edit("specs/auth/spec.md", "Refs: D1, G1\n", "Refs: G1\n")
      |> edit("specs/auth/spec.md", "Refs: D1\n", "Refs: G1\n")

    assert {"change.md",
            "decision D1 was made by the user, but no requirement cites it; cite D1 on a " <>
              "requirement's Refs: line, or remove the decision"} in errors(uncited)
  end

  test "every added and modified requirement needs a Must" do
    should =
      edit(
        input(),
        "qa-scenarios.md",
        "    priority: must\n    covers:\n      - {capability: auth, requirement: Sign out",
        "    priority: should\n    covers:\n      - {capability: auth, requirement: Sign out"
      )

    errors = errors(should)

    assert {"specs/auth/spec.md",
            "requirement \"Sign out\" is covered by no Must scenario in qa-scenarios.md; " <>
              "add a Must scenario that covers it"} in errors

    refute has?(errors, "specs/auth/spec.md", "\"Sessions last 30 days\" is covered")
    refute has?(errors, "specs/auth/spec.md", "\"Remember me\" is covered")

    assert has?(
             errors(edit(input(), "qa-scenarios.md", "scenario: Day 31", "scenario: Day 32")),
             "qa-scenarios.md",
             "covers scenario \"Day 32\", which requirement \"Sessions last 30 days\" does not have"
           )

    assert {"qa-scenarios.md",
            ~s(scenarios[1]: covers auth: "Sign off", which neither this change nor ) <>
              "goodflows/specs has; fix the covers entry to name an existing requirement"} in errors(
             edit(input(), "qa-scenarios.md", "requirement: Sign out,", "requirement: Sign off,")
           )

    assert has?(
             errors(
               edit(
                 input(),
                 "qa-scenarios.md",
                 "covers:\n      - {capability: auth, requirement: Sign out, implied: true}",
                 "covers:\n      - {capability: auth}"
               )
             ),
             "qa-scenarios.md",
             "each covers entry names a capability and a requirement"
           )
  end

  test "delta targets are checked against the durable spec" do
    removed = with_spec(input(), "### Requirement: Remember me\nA checkbox.\n\n", "")

    assert {"specs/auth/spec.md",
            "REMOVED requirement \"Remember me\" is not in goodflows/specs/auth/spec.md; " <>
              "fix the name to match a requirement there"} in errors(removed)

    assert has?(
             errors(
               edit(
                 input(),
                 "specs/auth/spec.md",
                 "### Requirement: Sessions last 30 days",
                 "### Requirement: Sign out"
               )
             ),
             "specs/auth/spec.md",
             "ADDED requirement \"Sign out\" is already in"
           )

    assert {"specs/auth/spec.md",
            ~s(RENAMED requirement "Login" to "Sign out", which goodflows/specs/auth/spec.md ) <>
              "already has; choose a TO: name it does not have"} in errors(
             edit(
               input(),
               "specs/auth/spec.md",
               "TO: `### Requirement: Sign in`",
               "TO: `### Requirement: Sign out`"
             )
           )

    modified = with_spec(input(), "### Requirement: Sign out", "### Requirement: Log out")

    assert {"specs/auth/spec.md",
            "MODIFIED requirement \"Sign out\" is not in goodflows/specs/auth/spec.md; " <>
              "fix the name to match a requirement there, or list it under ADDED if it is new"} in errors(
             modified
           )
  end

  test "a missing target names the active stored change that adds it, as 0.15.0 does" do
    adds = fn name ->
      %{
        "specs/auth/spec.md" =>
          "## ADDED Requirements\n\n### Requirement: #{name}\nRefs: G1\nX.\n"
      }
    end

    renames = %{
      "specs/auth/spec.md" =>
        "## RENAMED Requirements\n\n- FROM: `### Requirement: Login`\n" <>
          "- TO: `### Requirement: Passkeys`\n"
    }

    hint =
      "MODIFIED requirement \"Passkeys\" is not in goodflows/specs/auth/spec.md; " <>
        "active change add-passkeys adds this requirement; add add-passkeys to depends_on"

    base = with_passkeys("depends_on: []")

    for active <- [
          %{"add-passkeys" => adds.("Passkeys"), "add-other" => adds.("Other")},
          %{"add-passkeys" => renames, "add-zzz" => adds.("Passkeys")}
        ] do
      assert {"specs/auth/spec.md", hint} in errors(Map.put(base, :active, active))
    end

    # Neither the change itself, a dependency already applied, nor another
    # capability's delta is named.
    for active <- [
          %{"add-login" => adds.("Passkeys")},
          %{
            "add-passkeys" => %{
              "specs/billing/spec.md" => adds.("Passkeys")["specs/auth/spec.md"]
            }
          }
        ] do
      refute has?(errors(Map.put(base, :active, active)), "specs/auth/spec.md", "active change")
    end

    applied =
      Map.put(with_passkeys("depends_on: [add-passkeys]"), :active, %{
        "add-passkeys" => adds.("Passkeys")
      })

    assert errors(applied) == []
  end

  test "a delta of a capability the snapshot lacks starts a new spec" do
    added = @delta |> String.split("## MODIFIED") |> hd()

    new =
      input(specs: %{})
      |> edit("specs/auth/spec.md", @delta, added)
      |> edit(
        "qa-scenarios.md",
        "      - {capability: auth, requirement: Sign out, implied: true}",
        "      - {capability: auth, requirement: Sessions last 30 days, implied: true}"
      )

    assert errors(new) == []
  end

  test "front matter problems are all listed" do
    errors =
      errors(
        edit(
          input(),
          "change.md",
          "id: add-login\nsize: small",
          "id: add-logout\nsize: tiny\nowner: me"
        )
      )

    for problem <- [
          "id must be add-login",
          "size must be small or project",
          "unknown field owner"
        ] do
      assert has?(errors, "change.md", problem), problem
    end

    assert has?(
             errors(
               edit(input(), "change.md", "capabilities: [auth]", "capabilities: [auth, billing]")
             ),
             "change.md",
             "capability billing has no delta at specs/billing/spec.md; " <>
               "add that delta or drop billing from capabilities"
           )

    assert has?(
             errors(edit(input(), "change.md", "Sign in.", "Sign in. TODO pick a provider")),
             "change.md",
             "line 19: TBD or TODO"
           )

    missing =
      input()
      |> edit("change.md", "non_goals: []\n", "")
      |> edit(
        "change.md",
        "  - {id: D2, question: Where do failures go?, answer: back to the form, by: agent, why: simplest}",
        "  - {id: D2, question: Where?, answer: there, by: someone, why: \"\", extra: 1}\n  - {id: G1, text: x}"
      )
      |> errors()

    for problem <- [
          "non_goals is required",
          "decisions[1]: unknown field extra",
          "decisions[1]: why must be a nonempty string",
          "decisions[1]: by must be user or agent",
          "decisions[2]: unknown field text",
          "id G1 is used twice; goal and decision ids share one namespace; " <>
            "give each goal and decision its own id"
        ] do
      assert has?(missing, "change.md", problem), "#{problem}: #{inspect(missing)}"
    end
  end

  test "an empty left_to_builder is a warning and a blank entry an error" do
    empty =
      edit(input(), "change.md", "left_to_builder: [The form's layout]", "left_to_builder: []")

    assert has?(Validator.check(empty).warnings, "change.md", "left_to_builder is empty")

    blank =
      edit(
        input(),
        "change.md",
        "left_to_builder: [The form's layout]",
        "left_to_builder: [\" \"]"
      )

    assert has?(errors(blank), "change.md", "left_to_builder must list nonempty strings")
  end

  test "malformed deltas are errors in the delta" do
    bad =
      input()
      |> edit(
        "specs/auth/spec.md",
        "## REMOVED Requirements",
        "## Notes\n\n### Requirement: Stray\n\n## REMOVED Requirements"
      )
      |> edit("specs/auth/spec.md", "- TO: `### Requirement: Sign in`", "### Requirement: Other")

    errors = errors(bad)

    assert {"specs/auth/spec.md",
            "unknown section \"## Notes\"; a delta has ADDED, MODIFIED, REMOVED and RENAMED " <>
              "Requirements sections; rename it to one of those or delete it"} in errors

    assert {"specs/auth/spec.md",
            "\"### Requirement: Stray\" is outside an ADDED, MODIFIED or REMOVED Requirements " <>
              "section; move it under one of those sections"} in errors

    assert {"specs/auth/spec.md",
            "RENAMED Requirements lists - FROM: and - TO: lines, not ### headings; " <>
              "write the rename as a - FROM: line and a - TO: line"} in errors

    assert {"specs/auth/spec.md",
            "a RENAMED FROM: line has no TO: line; " <>
              "add its - TO: `### Requirement: <new name>` line"} in errors

    empty = input(files: %{"specs/auth/spec.md" => "# Nothing\n"})

    assert {"specs/auth/spec.md",
            "the delta changes no requirement; add an ADDED, MODIFIED, REMOVED or RENAMED " <>
              "requirement, or delete the file"} in errors(empty)

    unpaired =
      edit(input(), "specs/auth/spec.md", "- TO: `### Requirement: Sign in`\n", "")

    assert {"specs/auth/spec.md",
            "a RENAMED FROM: line has no TO: line; " <>
              "add its - TO: `### Requirement: <new name>` line"} in errors(unpaired)

    doubled =
      edit(
        input(),
        "specs/auth/spec.md",
        "- FROM: `### Requirement: Login`\n",
        "- FROM: `### Requirement: Logon`\n- FROM: `### Requirement: Login`\n"
      )

    assert {"specs/auth/spec.md",
            "a RENAMED FROM: line has no TO: line; " <>
              "add its - TO: `### Requirement: <new name>` line"} in errors(doubled)
  end

  test "more than three spec scenarios and too many requirements are warnings" do
    scenarios =
      Enum.map_join(1..4, "\n", &"#### Scenario: S#{&1}\n- **WHEN** x\n- **THEN** y\n")

    many =
      edit(
        input(),
        "specs/auth/spec.md",
        "#### Scenario: Day 31\n",
        scenarios <> "\n#### Scenario: Day 31\n"
      )

    assert has?(Validator.check(many).warnings, "specs/auth/spec.md", "has 5 scenarios")

    added =
      Enum.map_join(1..8, "\n", &"### Requirement: Extra #{&1}\nRefs: G1\nX SHALL y.\n")

    covers =
      Enum.map_join(
        1..8,
        "",
        &"\n      - {capability: auth, requirement: Extra #{&1}, implied: true}"
      )

    big =
      input()
      |> edit(
        "specs/auth/spec.md",
        "## MODIFIED Requirements",
        added <> "\n## MODIFIED Requirements"
      )
      |> edit(
        "qa-scenarios.md",
        "requirement: Sign out, implied: true}",
        "requirement: Sign out, implied: true}" <> covers
      )

    assert errors(big) == []

    assert has?(
             Validator.check(big).warnings,
             nil,
             "11 requirements is more than 8 for a small change"
           )

    chore = edit(big, "change.md", "size: small", "type: chore\nsize: small")

    assert [{nil, "11 requirements is more than 8 for a small change" <> _}] =
             Validator.check(chore).warnings
  end

  test "an unknown type is named in its error, shortened and escaped" do
    for {type, found} <- [
          {"docs", ~s(not "docs";)},
          {String.duplicate("x", 40), ~s(not "#{String.duplicate("x", 32)}…";)},
          {~S("a\nb"), ~S(not "a\nb";)}
        ] do
      typed = edit(input(), "change.md", "size: small", "type: #{type}\nsize: small")
      assert has?(errors(typed), "change.md", found), type
    end
  end

  test "qa-scenarios.md is required and checked as an intent set" do
    assert {"qa-scenarios.md",
            "missing; a feature needs an intent scenario set; add qa-scenarios.md with " <>
              "format qa-scenarios/2 and source intent"} in errors(%{
             input()
             | files: Map.delete(input().files, "qa-scenarios.md")
           })

    no_section =
      edit(input(), "qa-scenarios.md", "### 2. Sign out ends sessions (Must)", "### Two")

    assert {"qa-scenarios.md",
            "scenario 2 has no \"### 2. <name>\" heading under ## Scenarios; add one"} in errors(
             no_section
           )

    same_id = edit(input(), "qa-scenarios.md", "  - id: 2\n", "  - id: 1\n")

    assert {"qa-scenarios.md", "scenario id 1 appears twice; give each scenario its own id"} in errors(
             same_id
           )

    twice =
      edit(
        input(),
        "qa-scenarios.md",
        "### 2. Sign out ends sessions (Must)",
        "### 1. Again\n\n### 2. Sign out"
      )

    assert {"qa-scenarios.md",
            "scenario 1 has more than one heading; keep one heading per scenario"} in errors(
             twice
           )

    no_heading = edit(input(), "qa-scenarios.md", "## Scenarios", "## Steps")

    assert {"qa-scenarios.md",
            "the body has no \"## Scenarios\" heading; add one above the scenario headings"} in errors(
             no_heading
           )
  end

  test "validate checks the verification format" do
    base = "0123456789abcdef0123456789abcdef01234567"

    stamp =
      "---\nformat: goodflows-verification/1\nchange: add-logout\nbase: #{base}\n" <>
        "deltas: {auth: abc}\nfiles: {a.rs: null}\nopen: [\"\"]\nby: me\n---\n"

    errors = errors(input(files: %{"verification.md" => stamp}))

    for problem <- [
          "unknown field by",
          "change must be add-login",
          "deltas[auth] must be a lowercase SHA-256",
          "open must list nonempty strings"
        ] do
      assert has?(errors, "verification.md", problem), problem
    end

    refute has?(errors, "verification.md", "files[a.rs]")

    good =
      "---\nformat: goodflows-verification/1\nchange: add-login\nbase: #{base}\n" <>
        "deltas: {}\nfiles: {}\nopen: []\n---\n"

    assert errors(input(files: %{"verification.md" => good})) == []
  end

  test "artifact paths or folders equal ignoring case are errors" do
    errors =
      errors(
        input(artifacts: ["artifacts/Shots/a.png", "artifacts/shots/b.png", "artifacts/c.png"])
      )

    assert {"artifacts/Shots/a.png", message} = List.keyfind(errors, "artifacts/Shots/a.png", 0)
    assert message =~ "artifacts/shots/b.png"
    assert List.keyfind(errors, "artifacts/shots/b.png", 0)
    refute List.keyfind(errors, "artifacts/c.png", 0)
  end

  # add-login modifies Passkeys, which stored change add-passkeys adds.
  defp with_passkeys(depends_on, passkeys \\ :apply) do
    files = %{
      "change.md" => @passkeys,
      "specs/auth/spec.md" =>
        "## ADDED Requirements\n\n### Requirement: Passkeys\nRefs: G1\nPasskeys SHALL work.\n"
    }

    dependency =
      case passkeys do
        :apply -> {:apply, [], files}
        other -> other
      end

    input(dependencies: %{"add-passkeys" => dependency})
    |> edit(
      "specs/auth/spec.md",
      "## REMOVED Requirements",
      "### Requirement: Passkeys\nRefs: G1\nPasskeys SHALL also work on Android.\n\n## REMOVED Requirements"
    )
    |> edit("change.md", "depends_on: []", depends_on)
    |> edit(
      "qa-scenarios.md",
      "      - {capability: auth, requirement: Sign out, implied: true}",
      "      - {capability: auth, requirement: Sign out, implied: true}\n      - {capability: auth, requirement: Passkeys, implied: true}"
    )
  end

  test "targets resolve with the dependencies' deltas applied" do
    assert has?(
             errors(with_passkeys("depends_on: []")),
             "specs/auth/spec.md",
             "MODIFIED requirement \"Passkeys\" is not in goodflows/specs/auth/spec.md"
           )

    assert errors(with_passkeys("depends_on: [add-passkeys]")) == []
  end

  test "a dependency in the snapshot is not applied again" do
    errors = errors(with_passkeys("depends_on: [add-passkeys]", :in_snapshot))
    assert has?(errors, "specs/auth/spec.md", "MODIFIED requirement \"Passkeys\" is not in")
    refute has?(errors, "change.md", "add-passkeys")
  end

  test "dependencies must be stored, not abandoned, with a version, or archived" do
    for {dependency, text} <- [
          {:unknown, "depends_on names nope, which is neither a stored change"},
          {:abandoned, "depends_on names nope, which is abandoned"},
          {:no_version, "depends_on names nope, which has no version yet"}
        ] do
      bad =
        input(dependencies: %{"nope" => dependency})
        |> edit("change.md", "depends_on: []", "depends_on: [nope]")

      assert has?(errors(bad), "change.md", text), text
    end

    archived =
      input(dependencies: %{"nope" => :in_snapshot})
      |> edit("change.md", "depends_on: []", "depends_on: [nope]")

    assert errors(archived) == []

    through =
      input(
        dependencies: %{
          "mid" => {:apply, ["gone"], %{"change.md" => @passkeys}},
          "gone" => :abandoned
        }
      )
      |> edit("change.md", "depends_on: []", "depends_on: [mid]")

    assert has?(
             errors(through),
             "change.md",
             "depends_on reaches gone through mid, which is abandoned"
           )
  end

  test "cycles name their path" do
    self_cycle = edit(input(), "change.md", "depends_on: []", "depends_on: [add-login]")

    assert has?(
             errors(self_cycle),
             "change.md",
             "depends_on makes a cycle: add-login → add-login; " <>
               "remove one of these ids from depends_on to break it"
           )

    other =
      input(dependencies: %{"other" => {:apply, ["add-login"], %{"change.md" => @passkeys}}})
      |> edit("change.md", "depends_on: []", "depends_on: [other]")

    assert has?(errors(other), "change.md", "cycle: add-login → other → add-login")
  end

  test "without a snapshot a change that reads specs gets one upload error and other rules run" do
    errors = errors(input(specs: nil) |> edit("specs/auth/spec.md", "Refs: G1\n", ""))

    assert [{nil, message}] = Enum.filter(errors, &match?({nil, _}, &1))
    assert message =~ "upload the project's specs"
    refute has?(errors, "specs/auth/spec.md", "is not in")
    refute has?(errors, "qa-scenarios.md", "which neither")
    assert has?(errors, "specs/auth/spec.md", "\"Sign out\" has no Refs: line")

    no_delta = %{
      input(specs: nil)
      | files: %{
          "change.md" =>
            @change
            |> String.replace("capabilities: [auth]", "capabilities: []")
            |> String.replace("by: user", "by: agent"),
          "qa-scenarios.md" =>
            String.replace(
              @set,
              ~r/    covers:\n      - \{capability: auth, requirement: [^\n]*\n/,
              ""
            )
        }
    }

    assert errors(no_delta) == []

    covering = %{
      no_delta
      | files: Map.put(no_delta.files, "qa-scenarios.md", @set)
    }

    assert [{nil, _upload}] = errors(covering)
  end

  # One fixture per 0.15.0 rule the tests above leave out. Each message is
  # 0.15.0's, with the next step the server appends to some of them.
  @stamp_base "0123456789abcdef0123456789abcdef01234567"

  defp stamp(fields),
    do:
      "---\nformat: goodflows-verification/1\nchange: add-login\n" <>
        fields <> "\nopen: []\n---\n"

  test "each remaining 0.15.0 rule names its file and message" do
    billing = """
    ## ADDED Requirements

    ### Requirement: Invoices
    Refs: G1
    Invoices SHALL be sent.
    """

    for {input, path, message} <- [
          {edit(input(), "change.md", "door: two_way", "door: sideways"), "change.md",
           "door must be one_way or two_way"},
          {edit(input(), "change.md", "capabilities: [auth]", "capabilities: [auth, auth]"),
           "change.md", "capability auth is listed twice; list it once"},
          {edit(input(), "change.md", "capabilities: [auth]", "capabilities: [auth, Auth_2]"),
           "change.md",
           "capabilities must be names such as change-requests or area/name (a-z, 0-9 and -)"},
          {edit(input(), "change.md", "depends_on: []", "depends_on: [Not An Id]"), "change.md",
           "depends_on must list change ids"},
          {edit(input(), "change.md", "non_goals: []", "non_goals: none"), "change.md",
           "non_goals must be a list; write it as a YAML list such as [a, b]"},
          {edit(input(), "change.md", "non_goals: []", "non_goals: [just text]"), "change.md",
           "non_goals[0]: must be a mapping; write it as key: value fields"},
          {edit(input(), "change.md", "id: add-login\nsize", "id: add-login\nowner: me\nsize"),
           "change.md", "unknown field owner; remove it"},
          {edit(
             input(),
             "change.md",
             "why: simplest}",
             "why: simplest, extra: 1}"
           ), "change.md", "decisions[1]: unknown field extra; remove it"},
          {edit(
             input(),
             "change.md",
             "goals: [{id: G1, text: People sign in with email}]",
             "goals: [{id: G1, text: People sign in with email}, {id: \"G 2!\", text: x}]"
           ), "change.md",
           "goals[1]: id must be up to 32 letters, digits, ., _ or -, such as G1 or D2"},
          {edit(
             input(),
             "change.md",
             "why: matches the mobile app}",
             "why: matches the mobile app, rejected: [\"\"]}"
           ), "change.md", "decisions[0]: rejected must list the options not chosen"},
          {input(files: %{"specs/billing/spec.md" => billing}), "specs/billing/spec.md",
           "capability billing is not listed in change.md's capabilities; " <>
             "add billing to capabilities or delete this delta"},
          {input(specs: %{"goodflows/specs/auth/spec.md" => "# auth Specification\n"}), nil,
           "goodflows/specs/auth/spec.md: has no \"## Requirements\" heading; add that heading " <>
             "to the spec and upload the project's specs again"},
          {edit(
             input(),
             "qa-scenarios.md",
             "{capability: auth, requirement: Sign out, implied: true}",
             "{capability: auth, requirement: Sign out}"
           ), "qa-scenarios.md",
           "scenarios[1]: each covers entry has a scenario name or implied: true"},
          {edit(input(), "specs/auth/spec.md", "### Requirement: Sign out", "### Sign out"),
           "specs/auth/spec.md", "\"### Sign out\" must be \"### Requirement: <name>\""},
          {edit(
             input(),
             "specs/auth/spec.md",
             "- FROM: `### Requirement: Login`",
             "- FROM: Login"
           ), "specs/auth/spec.md", "RENAMED lines read - FROM: `### Requirement: <old name>`"},
          {edit(input(), "specs/auth/spec.md", "- FROM: `### Requirement: Login`\n", ""),
           "specs/auth/spec.md",
           "each RENAMED - TO: `### Requirement: <new name>` line follows its - FROM: line"},
          {input(files: %{"verification.md" => ""}), "verification.md",
           "is empty; write it with goodflows change verified"},
          {input(files: %{"verification.md" => stamp("base: abc123\ndeltas: {}\nfiles: {}")}),
           "verification.md", "base must be a full lowercase commit SHA"},
          {input(
             files: %{
               "verification.md" =>
                 "---\nformat: goodflows-verification/2\nchange: add-login\n" <>
                   "base: #{@stamp_base}\ndeltas: {}\nfiles: {}\nopen: []\n---\n"
             }
           ), "verification.md", "format must be goodflows-verification/1"},
          {input(files: %{"verification.md" => stamp("deltas: {}\nfiles: {}")}),
           "verification.md", "base is required"},
          {input(files: %{"verification.md" => "Verified by hand.\n"}), "verification.md",
           "must start with YAML front matter between --- lines"},
          {input(
             files: %{
               "verification.md" => stamp("base: #{@stamp_base}\ndeltas: [auth]\nfiles: {}")
             }
           ), "verification.md", "deltas must be a mapping; write it as path: SHA-256 entries"}
        ] do
      assert {path, message} in errors(input), "#{message}: #{inspect(errors(input))}"
    end
  end

  test "a goal no requirement cites is a warning" do
    uncited =
      edit(
        input(),
        "change.md",
        "goals: [{id: G1, text: People sign in with email}]",
        "goals: [{id: G1, text: People sign in with email}, {id: G2, text: Nobody cites this}]"
      )

    report = Validator.check(uncited)
    assert report.errors == []

    assert {"change.md",
            "goal G2 is cited by no requirement; cite G2 on a requirement's Refs: line"} in report.warnings
  end
end
