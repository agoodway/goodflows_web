defmodule GoodFlows.ChangeRequestFixtures do
  @moduledoc """
  Builders for change request tests: SHAs, `git-facts/1` documents,
  `change-claims/2` files and HTTP helpers for the change request API.
  """

  import Phoenix.ConnTest
  import Plug.Conn

  @endpoint GoodFlowsWeb.Endpoint

  @doc "A deterministic 40-hex SHA for `n`."
  def sha(n) when is_integer(n),
    do: n |> Integer.to_string(16) |> String.downcase() |> String.pad_leading(40, "0")

  @doc "A file entry."
  def file(path, attrs \\ %{}) do
    Map.merge(
      %{"path" => path, "status" => "modified", "additions" => 1, "deletions" => 0},
      Map.new(attrs, fn {k, v} -> {to_string(k), v} end)
    )
  end

  @doc """
  A valid `git-facts/1` document for `head`. Options: `:target`
  (default `main`), `:merge_base` (default `sha(0)`), `:files` (the diff
  and the single commit's changed files), `:patch_id` (`diff.patch_id`,
  absent by default).
  """
  def git_facts(head, opts \\ []) do
    files = Keyword.get(opts, :files, [file("lib/a.ex")])
    merge_base = Keyword.get(opts, :merge_base, sha(0))

    diff =
      case Keyword.fetch(opts, :patch_id) do
        {:ok, patch_id} -> %{"files" => files, "patch_id" => patch_id}
        :error -> %{"files" => files}
      end

    %{
      "format" => "git-facts/1",
      "head" => head,
      "target" => %{"branch" => Keyword.get(opts, :target, "main"), "merge_base" => merge_base},
      "commits" => [%{"sha" => head, "parents" => [merge_base], "changed_files" => files}],
      "diff" => diff
    }
  end

  @doc "Default front matter for `head`, merged with `overrides`."
  def front_matter(head, overrides \\ %{}) do
    Map.merge(
      %{
        "format" => "change-claims/2",
        "cr" => nil,
        "head" => head,
        "door" => "two_way",
        "door_reason" => "Reverting the commit undoes it",
        "reach" => "Only the change request API",
        "safe_because" => [
          %{
            "fact" => "Numbers are per project",
            "location" => "app/lib/good_flows/change_requests.ex:1",
            "proof" => "ran",
            "evidence" => ["app/test/good_flows/change_requests_test.exs:1"]
          }
        ],
        "left_open" => [],
        "questions" => [],
        "decisions" => []
      },
      overrides
    )
  end

  @doc "A claims file whose YAML front matter is `front_matter` (as JSON flow YAML)."
  def claims(front_matter, body \\ "# What changed\n\nA change.\n"),
    do: "---\n" <> Jason.encode!(front_matter) <> "\n---\n" <> body

  @doc """
  A valid workflow-run upload document for `workflow` on `commit` with
  `outcome` (`passed`, `failed` or `cancelled`). Options: `:started_at`,
  `:dirty`.
  """
  def run_document(commit, outcome, opts \\ []) do
    results =
      if outcome == "failed",
        do: [
          %{
            "name" => "test",
            "status" => "failed",
            "exit_code" => 1,
            "command" => "mix test",
            "error" => "exited with 1",
            "duration_ms" => 1,
            "started" => true,
            "blocked_ms" => 0,
            "queued_ms" => 0
          }
        ],
        else: []

    source =
      case Keyword.fetch(opts, :dirty) do
        {:ok, dirty} -> %{"commit" => commit, "dirty" => dirty}
        :error -> %{"commit" => commit}
      end

    %{
      "schema_version" => 1,
      "workflow" => Keyword.get(opts, :workflow, "ci"),
      "run_id" => Ecto.UUID.generate(),
      "started_at" => Keyword.get(opts, :started_at, "2026-11-05T12:00:00Z"),
      "outcome" => outcome,
      "duration_ms" => 0,
      "parallelism" => 1,
      "graph_sha256" => String.duplicate("ab", 32),
      "max_in_flight" => 0,
      "host" => %{"os" => "linux", "arch" => "x86_64", "logical_cpus" => 1},
      "source" => source,
      "results" => results
    }
  end

  @doc "Posts JSON (encoded unless a binary) to `path`."
  def post_json(conn, path, body) do
    conn
    |> put_req_header("content-type", "application/json")
    |> post(path, if(is_binary(body), do: body, else: Jason.encode!(body)))
  end

  @doc "Puts JSON to `path`."
  def put_json(conn, path, body) do
    conn
    |> put_req_header("content-type", "application/json")
    |> put(path, if(is_binary(body), do: body, else: Jason.encode!(body)))
  end

  @doc "Posts a Markdown claims file to `path`."
  def post_markdown(conn, path, body, content_type \\ "text/markdown") do
    conn
    |> put_req_header("content-type", content_type)
    |> post(path, body)
  end

  @doc "The change requests path of `slug`."
  def crs_path(slug), do: "/api/v1/projects/#{slug}/change-requests"

  @doc "The path of change request `number` of `slug`, plus `suffix`."
  def cr_path(slug, number, suffix \\ ""),
    do: "/api/v1/projects/#{slug}/change-requests/#{number}#{suffix}"

  @doc """
  Creates a change request through the API and returns its `data`. A
  `change_id` the project has no stored change for is first stored and
  approved (`approve_change!/3`), as a change request opens only for an
  approved change.
  """
  def create_cr(conn, slug, attrs \\ %{}) do
    if id = attrs["change_id"], do: approve_change!(conn, slug, id)
    body = Map.merge(%{"title" => "Add login", "source_branch" => "feat/login"}, attrs)
    conn |> post_json(crs_path(slug), body) |> json_response(201) |> Map.fetch!("data")
  end

  @doc """
  Opens a change request in `project` through `conn` and sets its
  `change_id` to `change_id` directly, as a change request opened before
  changes had to be stored and approved could link any id. Returns its
  `data` with that `change_id`.
  """
  def create_cr_linked_before!(conn, project, change_id, attrs \\ %{}) do
    cr = create_cr(conn, project.slug, attrs)

    GoodFlows.ChangeRequests.ChangeRequest
    |> GoodFlows.Repo.get_by!(project_id: project.id, number: cr["number"])
    |> Ecto.Changeset.change(change_id: change_id)
    |> GoodFlows.Repo.update!()

    Map.put(cr, "change_id", change_id)
  end

  @doc """
  Creates the stored change `id` in project `slug` through the API, pushes
  version 1 with a `change.md` and a `qa-scenarios.md`, and moves it to
  `ready_for_agent` with that version. Does nothing when the project
  already has the change. The project's approver policy must let `conn`'s
  key approve.
  """
  def approve_change!(conn, slug, id) do
    changes = "/api/v1/projects/#{slug}/changes"

    if conn |> post_json(changes, %{"id" => id, "title" => id}) |> Map.fetch!(:status) == 201 do
      files = %{"change.md" => change_md(id), "qa-scenarios.md" => qa_md(id)}
      source = %{"commit" => nil, "branch" => nil, "dirty" => false}

      conn
      |> post_json("#{changes}/#{id}/versions", %{
        "files" => files,
        "source" => source,
        "base_version" => 0
      })
      |> json_response(201)

      conn
      |> post_json("#{changes}/#{id}/state", %{"to" => "ready_for_agent", "version" => 1})
      |> json_response(200)
    end

    :ok
  end

  defp change_md(id),
    do:
      "---\nformat: goodflows-change/2\nid: #{id}\nsize: small\ndoor: two_way\n---\n\n## Why\n\nBecause.\n"

  defp qa_md(id) do
    """
    ---
    format: qa-scenarios/2
    source: intent
    change: "#{id}"
    specs: uncommitted
    review: null
    scenarios:
      - id: 1
        name: "Log in"
        priority: must
    ---

    ### 1. Log in (Must)
    """
  end
end
