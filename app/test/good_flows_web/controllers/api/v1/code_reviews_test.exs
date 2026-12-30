defmodule GoodFlowsWeb.Api.V1.CodeReviewsTest do
  @moduledoc "The code review routes of a change request (the `code-reviews` capability)."
  use GoodFlowsWeb.ConnCase, async: true
  use Mimic

  import Ecto.Query
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.CodeReviewFixtures
  import GoodFlows.MergeFixtures, only: [retarget: 4]
  import GoodFlows.ReviewFixtures
  import GoodFlows.SpryFixtures
  import OpenApiSpex.TestAssertions

  alias GoodFlows.Accounts.{AccountUser, ApiKey}
  alias GoodFlows.Caches.Keys
  alias GoodFlows.ChangeRequests
  alias GoodFlows.ChangeRequests.Grading
  alias GoodFlows.CodeReviews
  alias GoodFlows.FeatureIndex
  alias GoodFlows.Projects.Project
  alias GoodFlows.Repo
  alias GoodFlows.ReviewPolicies
  alias GoodFlowsWeb.ApiSpec

  # An em space and a no-break space: blank, but not to an ASCII-only trim.
  @blank "\u2003\u00A0"
  @max_report 1_048_576

  setup :api_setup

  setup ctx do
    slug = project_fixture(ctx.account).slug
    number = create_cr(ctx.sk_conn, slug)["number"]
    head = sha(10)
    facts!(ctx.sk_conn, slug, number, head)
    claims!(ctx.sk_conn, slug, number, head)
    %{slug: slug, number: number, head: head}
  end

  defp post_review(conn, ctx, body),
    do: post_json(conn, code_reviews_path(ctx.slug, ctx.number), body)

  defp review!(ctx, review, status \\ 201),
    do: code_review!(ctx.sk_conn, ctx.slug, ctx.number, review, status)

  defp reviews(ctx, conn \\ nil), do: code_reviews(conn || ctx.sk_conn, ctx.slug, ctx.number)

  defp read(ctx, id, conn \\ nil),
    do: read_code_review(conn || ctx.sk_conn, ctx.slug, ctx.number, id)

  # Errors keyed by path; every message says something.
  defp errors(conn, status) do
    errors = json_response(conn, status)["errors"]
    for {_key, messages} <- errors, do: assert(List.first(List.wrap(messages)) =~ ~r/\w/)
    errors
  end

  defp refused(conn, status), do: errors(conn, status)["error"]

  defp three_findings do
    [
      finding("blocker", %{
        "path" => "lib/a.ex",
        "line" => 12,
        "suggested_fix" => "Check the scope first."
      }),
      finding("should_fix", %{"confidence" => "plausible", "path" => "lib/b.ex"}),
      finding("note")
    ]
  end

  describe "posting and reading" do
    test "a review reads back whole, alone and in the list, newest first", ctx do
      sent =
        code_review(ctx.head, %{
          "reviewer" => %{"name" => "gs-review", "model" => "model-1"},
          "findings" => three_findings()
        })

      created = review!(ctx, sent)
      other = code_review(sha(999))
      review!(ctx, other)

      assert Map.take(created, Map.keys(sent)) == Map.delete(sent, "format")
      assert created["finding_counts"] == %{"blocker" => 1, "should_fix" => 1, "note" => 1}
      assert {:ok, _time, 0} = DateTime.from_iso8601(created["inserted_at"])
      assert read(ctx, sent["review_id"]) == created

      membership = Repo.get!(AccountUser, ctx.sk_key.account_user_id)

      assert created["posted_by"] == %{
               "user_id" => membership.user_id,
               "key_id" => ctx.sk_key.id
             }

      assert [newest, oldest] = reviews(ctx)
      assert newest["review_id"] == other["review_id"]
      assert newest["finding_counts"] == %{"blocker" => 0, "should_fix" => 0, "note" => 0}
      assert newest["reviewer"] == %{"name" => "gs-review"}
      assert oldest == Map.drop(created, ~w(findings report))
    end

    test "every member's private key posts, and the poster outlives its key as null", ctx do
      review = code_review(ctx.head)

      posted = code_review!(ctx.member_sk_conn, ctx.slug, ctx.number, review)
      refute posted["posted_by"]["key_id"] == ctx.sk_key.id

      Repo.delete_all(from k in ApiKey, where: k.id == ^posted["posted_by"]["key_id"])
      user_id = posted["posted_by"]["user_id"]

      assert read(ctx, review["review_id"])["posted_by"] == %{
               "user_id" => user_id,
               "key_id" => nil
             }

      Repo.delete_all(from m in AccountUser, where: m.user_id == ^user_id)
      assert [%{"posted_by" => %{"user_id" => nil, "key_id" => nil}}] = reviews(ctx)
    end

    test "an unknown review, change request or account is 404", ctx do
      review = code_review(ctx.head)
      review!(ctx, review)
      upcased = String.upcase(review["review_id"])

      for id <- [Ecto.UUID.generate(), "nope", upcased] do
        conn = get(ctx.sk_conn, code_reviews_path(ctx.slug, ctx.number, "/" <> id))
        assert errors(conn, 404)
        refute conn.resp_body =~ id
      end

      other = create_cr(ctx.sk_conn, ctx.slug)["number"]
      path = code_reviews_path(ctx.slug, other, "/" <> review["review_id"])
      assert ctx.sk_conn |> get(path) |> json_response(404)

      assert ctx.other_conn |> get(code_reviews_path(ctx.slug, ctx.number)) |> json_response(404)
      assert ctx.other_conn |> post_review(ctx, code_review(ctx.head)) |> json_response(404)
    end
  end

  describe "validation" do
    test "each fault is an error on the key that holds it, and nothing is stored", ctx do
      at = fn overrides -> %{"findings" => [finding("note"), finding("note", overrides)]} end

      faults = [
        {%{"format" => "code-review/2"}, "format"},
        {%{"review_id" => String.upcase("a1b2c3d4-0000-4000-8000-00000000000a")}, "review_id"},
        {%{"review_id" => "a1b2c3d4"}, "review_id"},
        {%{"commit" => "abcdef0"}, "commit"},
        {%{"commit" => String.duplicate("A", 40)}, "commit"},
        {%{"commit" => String.duplicate("a", 40) <> "\n"}, "commit"},
        {%{"commit" => String.duplicate("a", 41)}, "commit"},
        {%{"dirty" => "false"}, "dirty"},
        {%{"outcome" => "approved"}, "outcome"},
        {%{"findings" => nil}, "findings"},
        {%{"report" => " \n" <> @blank}, "report"},
        {%{"report" => ""}, "report"},
        {%{"reviewer" => "gs-review"}, "reviewer"},
        {%{"reviewer" => %{}}, "reviewer.name"},
        {%{"reviewer" => %{"name" => @blank}}, "reviewer.name"},
        {%{"reviewer" => %{"name" => String.duplicate("é", 64) <> "a"}}, "reviewer.name"},
        {%{"reviewer" => %{"name" => "a\tb"}}, "reviewer.name"},
        {%{"reviewer" => %{"name" => "a\u0085b"}}, "reviewer.name"},
        {%{"reviewer" => %{"name" => "a", "model" => nil}}, "reviewer.model"},
        {%{"reviewer" => %{"name" => "a", "model" => ""}}, "reviewer.model"},
        {%{"reviewer" => %{"name" => "a", "model" => @blank}}, "reviewer.model"},
        {%{"reviewer" => %{"name" => "a", "model" => "a\u0085b"}}, "reviewer.model"},
        {%{"reviewer" => %{"name" => "a", "model" => String.duplicate("m", 129)}},
         "reviewer.model"},
        {%{"reviewer" => %{"name" => "a", "zzkey" => 1}}, "reviewer"},
        {%{"zzkey" => 1}, "body"},
        {%{"findings" => ["x"]}, "findings[0]"},
        {at.(%{"severity" => "critical"}), "findings[1].severity"},
        {at.(%{"confidence" => "likely"}), "findings[1].confidence"},
        {at.(%{"title" => @blank}), "findings[1].title"},
        {at.(%{"title" => String.duplicate("t", 301)}), "findings[1].title"},
        {at.(%{"description" => " "}), "findings[1].description"},
        {at.(%{"suggested_fix" => " "}), "findings[1].suggested_fix"},
        {at.(%{"suggested_fix" => nil}), "findings[1].suggested_fix"},
        {at.(%{"path" => nil}), "findings[1].path"},
        {at.(%{"path" => 7}), "findings[1].path"},
        {at.(%{"path" => ["lib/a.ex"]}), "findings[1].path"},
        {at.(%{"path" => ""}), "findings[1].path"},
        {at.(%{"path" => "/etc/passwd"}), "findings[1].path"},
        {at.(%{"path" => "lib/\na.ex"}), "findings[1].path"},
        {at.(%{"path" => "lib/\u007Fa.ex"}), "findings[1].path"},
        {at.(%{"path" => "lib/\u0085a.ex"}), "findings[1].path"},
        {at.(%{"path" => String.duplicate("p", 4_097)}), "findings[1].path"},
        {at.(%{"line" => 3}), "findings[1].line"},
        {at.(%{"path" => "a", "line" => 0}), "findings[1].line"},
        {at.(%{"path" => "a", "line" => 1.5}), "findings[1].line"},
        {at.(%{"path" => "a", "line" => nil}), "findings[1].line"},
        {at.(%{"zzkey" => 1}), "findings[1]"}
      ]

      for {overrides, key} <- faults do
        conn = post_review(ctx.sk_conn, ctx, code_review(ctx.head, overrides))
        assert {key, [key]} == {key, Map.keys(errors(conn, 422))}
        refute conn.resp_body =~ "zzkey"
      end

      for key <- ~w(format review_id commit dirty reviewer outcome findings report) do
        conn = post_review(ctx.sk_conn, ctx, Map.delete(code_review(ctx.head), key))
        assert Map.keys(errors(conn, 422)) == [key]
      end

      for key <- ~w(severity confidence title description) do
        finding = Map.delete(finding("note"), key)
        body = code_review(ctx.head, %{"findings" => [finding]})

        assert Map.keys(errors(post_review(ctx.sk_conn, ctx, body), 422)) == [
                 "findings[0].#{key}"
               ]
      end

      assert reviews(ctx) == []
    end

    test "values at their limits are accepted", ctx do
      review =
        code_review(String.duplicate("a", 64), %{
          "reviewer" => %{
            "name" => String.duplicate("é", 64),
            "model" => String.duplicate("m", 128)
          },
          "findings" => [
            finding("note", %{
              "title" => String.duplicate("é", 150),
              "path" => String.duplicate("p", 4_096),
              "line" => 1
            })
          ]
        })

      assert review!(ctx, review)["findings"] == review["findings"]
    end

    test "errors of the shared JSON rules are on body", ctx do
      post = &post_review(ctx.sk_conn, ctx, &1)

      nul = code_review(ctx.head, %{"findings" => [finding("note", %{"title" => "a\0b"})]})
      assert Map.keys(errors(post.(nul), 422)) == ["body"]

      too_big = finding("note", %{"path" => "a", "line" => 9_007_199_254_740_992})
      body = code_review(ctx.head, %{"findings" => [too_big]})
      assert Map.keys(errors(post.(body), 422)) == ["body"]

      assert Map.keys(errors(post.(~s({"format": 1, "format": 1})), 422)) == ["body"]
      assert Map.keys(errors(post.("[]"), 422)) == ["body"]
      assert json_response(post.("{"), 400)

      text = put_req_header(ctx.sk_conn, "content-type", "text/plain")
      assert text |> post(code_reviews_path(ctx.slug, ctx.number), "x") |> json_response(415)
      assert reviews(ctx) == []
    end
  end

  describe "limits" do
    test "a report holds 1,048,576 bytes and no more", ctx do
      report = String.duplicate("é", div(@max_report, 2))
      review = code_review(ctx.head, %{"report" => report})
      review!(ctx, review)
      assert read(ctx, review["review_id"])["report"] == report

      over = code_review(ctx.head, %{"report" => report <> "a"})
      assert Map.keys(errors(post_review(ctx.sk_conn, ctx, over), 422)) == ["report"]
      assert length(reviews(ctx)) == 1
    end

    test "a review holds 200 findings and no more", ctx do
      findings = List.duplicate(finding("should_fix"), 200)
      stored = review!(ctx, code_review(ctx.head, %{"findings" => findings}))
      assert stored["finding_counts"] == %{"blocker" => 0, "should_fix" => 200, "note" => 0}

      over = code_review(ctx.head, %{"findings" => [finding("note") | findings]})
      assert Map.keys(errors(post_review(ctx.sk_conn, ctx, over), 422)) == ["findings"]
      assert length(reviews(ctx)) == 1
    end

    test "a body of 2,097,152 bytes is read and one byte more is 413", ctx do
      json = Jason.encode!(code_review(ctx.head))
      pad = &(json <> String.duplicate(" ", &1 - byte_size(json)))

      assert ctx.sk_conn |> post_review(ctx, pad.(2_097_153)) |> json_response(413) == %{
               "errors" => %{
                 "detail" =>
                   "Body exceeds the limit of 2097152 bytes; shorten it and send it again"
               }
             }

      assert reviews(ctx) == []
      assert ctx.sk_conn |> post_review(ctx, pad.(2_097_152)) |> json_response(201)
    end

    test "a change request holds 100 reviews; a retry of one still answers", ctx do
      first = code_review(ctx.head)
      review!(ctx, first)
      for _n <- 2..100, do: review!(ctx, code_review(ctx.head))

      assert ctx.sk_conn |> post_review(ctx, code_review(ctx.head)) |> refused(409) ==
               "code_review_limit"

      assert review!(ctx, first, 200)["review_id"] == first["review_id"]
      changed = Map.put(first, "outcome", "dont_ship")
      assert ctx.sk_conn |> post_review(ctx, changed) |> refused(409) == "review_id_conflict"
      assert length(reviews(ctx)) == 100

      # The limit is per change request, and so is a review id.
      other = create_cr(ctx.sk_conn, ctx.slug)["number"]
      code_review!(ctx.sk_conn, ctx.slug, other, changed)
    end
  end

  describe "permanence" do
    test "the same review again is 200 and a different one under its id is 409", ctx do
      review = code_review(ctx.head, %{"findings" => three_findings()})
      stored = review!(ctx, review)

      # The same JSON value with its top-level keys in reverse order.
      reordered =
        review
        |> Enum.sort(:desc)
        |> Enum.map_join(",", fn {key, value} ->
          Jason.encode!(key) <> ":" <> Jason.encode!(value)
        end)

      assert review!(ctx, "{" <> reordered <> "}", 200) == stored
      assert code_review!(ctx.member_sk_conn, ctx.slug, ctx.number, review, 200) == stored

      for change <- [
            %{"outcome" => "dont_ship"},
            %{"report" => review["report"] <> " "},
            %{"findings" => Enum.reverse(review["findings"])},
            %{"reviewer" => %{"name" => "gs-review", "model" => "m"}}
          ] do
        conn = post_review(ctx.sk_conn, ctx, Map.merge(review, change))
        assert refused(conn, 409) == "review_id_conflict"
      end

      assert read(ctx, review["review_id"]) == stored
      assert length(reviews(ctx)) == 1
    end

    test "no route changes or deletes a review", ctx do
      review = code_review(ctx.head)
      stored = review!(ctx, review)
      path = code_reviews_path(ctx.slug, ctx.number, "/" <> review["review_id"])
      body = Jason.encode!(Map.put(review, "outcome", "dont_ship"))

      for method <- [:put, :patch, :delete, :post] do
        conn =
          ctx.sk_conn
          |> put_req_header("content-type", "application/json")
          |> dispatch(GoodFlowsWeb.Endpoint, method, path, body)

        assert json_response(conn, 404)
      end

      assert read(ctx, review["review_id"]) == stored
    end
  end

  describe "a finished change request" do
    for state <- ~w(closed merged) do
      test "that is #{state} refuses a new review and answers a retry", ctx do
        review = code_review(ctx.head)
        review!(ctx, review)
        finish!(ctx, unquote(state))

        assert ctx.sk_conn |> post_review(ctx, code_review(ctx.head)) |> refused(409) ==
                 "change_request_not_active"

        assert review!(ctx, review, 200)["review_id"] == review["review_id"]

        changed = Map.put(review, "outcome", "dont_ship")
        assert ctx.sk_conn |> post_review(ctx, changed) |> refused(409) == "review_id_conflict"

        invalid = code_review(ctx.head, %{"outcome" => "approved"})
        assert Map.keys(errors(post_review(ctx.sk_conn, ctx, invalid), 422)) == ["outcome"]
        assert [%{"covers_head" => true}] = reviews(ctx)
      end
    end

    test "is refused for its state before the limit of 100", ctx do
      for _n <- 1..100, do: review!(ctx, code_review(ctx.head))
      finish!(ctx, "closed")

      assert ctx.sk_conn |> post_review(ctx, code_review(ctx.head)) |> refused(409) ==
               "change_request_not_active"
    end
  end

  defp finish!(ctx, "closed") do
    path = cr_path(ctx.slug, ctx.number, "/close")
    assert ctx.sk_conn |> post_json(path, "") |> json_response(200)
  end

  defp finish!(ctx, "merged") do
    body = %{"merged_commit" => sha(77), "target_branch" => "main"}
    path = cr_path(ctx.slug, ctx.number, "/merged")
    assert ctx.sk_conn |> post_json(path, body) |> json_response(200)
  end

  # Reports a head whose commits are `commits`, oldest first: `{sha, path}`.
  defp head!(ctx, commits, target \\ "main") do
    {commits, _parent} =
      Enum.map_reduce(commits, sha(0), fn {sha, path}, parent ->
        {%{"sha" => sha, "parents" => [parent], "changed_files" => [file(path)]}, sha}
      end)

    files = commits |> Enum.flat_map(& &1["changed_files"]) |> Enum.uniq()
    head = List.last(commits)["sha"]
    facts = Map.put(git_facts(head, files: files, target: target), "commits", commits)
    path = cr_path(ctx.slug, ctx.number, "/git-facts")
    assert ctx.sk_conn |> post_json(path, facts) |> json_response(201)
  end

  defp covers(ctx) do
    for review <- reviews(ctx), into: %{} do
      assert read(ctx, review["review_id"])["covers_head"] == review["covers_head"]
      {review["review_id"], review["covers_head"]}
    end
  end

  describe "covers_head" do
    test "is true while only ignored files change after a committed review", ctx do
      clean = code_review(ctx.head)
      dirty = code_review(ctx.head, %{"dirty" => true})
      elsewhere = code_review(sha(999))
      assert review!(ctx, clean)["covers_head"] == true
      assert review!(ctx, dirty)["covers_head"] == false
      assert review!(ctx, elsewhere)["covers_head"] == false

      clean_only = %{
        clean["review_id"] => true,
        dirty["review_id"] => false,
        elsewhere["review_id"] => false
      }

      assert covers(ctx) == clean_only

      head!(ctx, [{ctx.head, "lib/a.ex"}, {sha(11), "docs/guide.txt"}])
      assert covers(ctx) == clean_only

      head!(ctx, [
        {ctx.head, "lib/a.ex"},
        {sha(11), "docs/guide.txt"},
        {sha(12), "lib/b.ex"},
        {sha(13), "docs/more.txt"}
      ])

      assert covers(ctx) |> Map.values() |> Enum.uniq() == [false]
    end

    test "is the same in the answer to a post, a retry and a read of an earlier commit", ctx do
      head!(ctx, [{ctx.head, "lib/a.ex"}, {sha(11), "docs/guide.txt"}])
      review = code_review(ctx.head)

      posted = review!(ctx, review)
      assert posted["covers_head"] == true
      assert read(ctx, review["review_id"]) == posted
      assert review!(ctx, review, 200) == posted
    end

    test "goes by the verdict's policy when a review is sent again after merge", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{"evidence" => %{"ignore_paths" => ["notes/**"]}})
      head!(ctx, [{ctx.head, "lib/a.ex"}, {sha(11), "notes/a.txt"}])
      review = code_review(ctx.head)
      posted = review!(ctx, review)
      finish!(ctx, "merged")
      policy!(ctx.sk_conn, ctx.slug, %{"evidence" => %{"ignore_paths" => []}}, 1)

      assert posted["covers_head"] == true
      assert review!(ctx, review, 200) == posted
    end

    test "goes by the head stored when the reviews are read, not one read earlier", ctx do
      project = Repo.get_by!(Project, account_id: ctx.account.id, slug: ctx.slug)
      {:ok, read_earlier} = ChangeRequests.get(project, ctx.number)
      facts!(ctx.sk_conn, ctx.slug, ctx.number, sha(11))
      review = code_review(ctx.head)
      assert review!(ctx, review)["covers_head"] == false

      assert [%{covers_head: false}] = CodeReviews.list(read_earlier)

      assert {:ok, %{covers_head: false}} =
               CodeReviews.get(read_earlier, review["review_id"])
    end

    test "is false when the reviewed commit left the head's history", ctx do
      review = code_review(ctx.head)
      review!(ctx, review)
      head!(ctx, [{sha(20), "docs/guide.txt"}])
      assert covers(ctx) == %{review["review_id"] => false}
    end

    test "goes by the Git facts for the current target branch after a retarget", ctx do
      review = code_review(ctx.head)
      review!(ctx, review)
      covered = %{review["review_id"] => true}
      not_covered = %{review["review_id"] => false}

      head!(ctx, [{ctx.head, "lib/a.ex"}, {sha(11), "docs/guide.txt"}])
      assert covers(ctx) == covered

      assert ctx.sk_conn |> retarget(ctx.slug, ctx.number, "dev") |> json_response(200)
      assert covers(ctx) == not_covered

      # The same head, with facts for both targets.
      head!(ctx, [{ctx.head, "lib/a.ex"}, {sha(11), "docs/guide.txt"}], "dev")
      assert covers(ctx) == covered

      assert ctx.sk_conn |> retarget(ctx.slug, ctx.number, "main") |> json_response(200)
      assert covers(ctx) == covered
    end

    test "is the verify runs' rule for every commit, a repeated one included" do
      ignore = ReviewPolicies.compiled(Ecto.UUID.generate()).ignore
      :rand.seed(:exsss, {1, 2, 3})

      for _ <- 1..500 do
        commits =
          for _ <- 1..Enum.random(1..6) do
            files = Enum.take_random(~w(docs/a.md docs/b.md lib/a.ex), Enum.random([0, 1, 1, 2]))
            %{"sha" => sha(Enum.random(1..6)), "changed_files" => Enum.map(files, &file/1)}
          end

        covered = CodeReviews.covered_commits(commits, ignore)

        for n <- 1..7 do
          expected = Grading.counts?(sha(n), sha(0), commits, ignore)
          assert {commits, n, sha(n) in covered} == {commits, n, expected}
        end
      end
    end

    test "checks each later file once, however many reviews there are", ctx do
      earlier = for n <- 1..20, do: {sha(100 + n), "docs/#{n}.txt"}
      for {commit, _path} <- earlier, do: review!(ctx, code_review(commit))
      head!(ctx, earlier ++ [{sha(200), "docs/last.txt"}])

      test = self()

      stub(FeatureIndex, :ignored?, fn file, ignore ->
        send(test, :checked)
        call_original(FeatureIndex, :ignored?, [file, ignore])
      end)

      assert ctx |> reviews() |> Enum.map(& &1["covers_head"]) |> Enum.uniq() == [true]
      {:messages, messages} = Process.info(self(), :messages)
      assert Enum.count(messages, &(&1 == :checked)) == 21
    end

    test "needs a head: a change request without one is covered by no review", ctx do
      number = create_cr(ctx.sk_conn, ctx.slug)["number"]
      posted = code_review!(ctx.sk_conn, ctx.slug, number, code_review(ctx.head))
      assert posted["covers_head"] == false
    end

    test "follows the policy while active and keeps the verdict's policy after merge", ctx do
      review = code_review(ctx.head)
      review!(ctx, review)
      head!(ctx, [{ctx.head, "lib/a.ex"}, {sha(11), "docs/guide.txt"}])

      settings = &%{"evidence" => %{"ignore_paths" => &1}}
      policy!(ctx.sk_conn, ctx.slug, settings.([]))
      assert covers(ctx) == %{review["review_id"] => false}

      policy!(ctx.sk_conn, ctx.slug, settings.(["docs/**"]), 1)
      assert covers(ctx) == %{review["review_id"] => true}

      finish!(ctx, "merged")
      policy!(ctx.sk_conn, ctx.slug, settings.([]), 2)
      assert covers(ctx) == %{review["review_id"] => true}
    end
  end

  describe "keys" do
    test "a public key reads the outline only and posts nothing", ctx do
      review =
        code_review(ctx.head, %{
          "reviewer" => %{"name" => "gs-review", "model" => "model-1"},
          "findings" => three_findings()
        })

      full = review!(ctx, review)

      hidden = %{"reviewer" => nil, "posted_by" => nil}
      outline = Map.merge(full, hidden)
      assert reviews(ctx, ctx.pk_conn) == [Map.drop(outline, ~w(findings report))]

      assert read(ctx, review["review_id"], ctx.pk_conn) ==
               Map.merge(outline, %{"findings" => nil, "report" => nil})

      assert ctx.pk_conn |> post_review(ctx, code_review(ctx.head)) |> json_response(403)
      assert ctx.pk_conn |> post_review(ctx, review) |> json_response(403)
      assert length(reviews(ctx)) == 1
    end

    test "a cache key gets 403 and no key 401 on every route", ctx do
      {:ok, project} = GoodFlows.Projects.get_project(ctx.account, ctx.slug)
      membership = Repo.get!(AccountUser, ctx.sk_key.account_user_id)
      {:ok, {_key, token}} = Keys.mint(membership, project, %{"access" => "read_write"})
      review = code_review(ctx.head)
      review!(ctx, review)

      for {conn, status} <- [{api_conn(token), 403}, {build_conn(), 401}] do
        assert conn |> post_review(ctx, code_review(ctx.head)) |> json_response(status)
        assert conn |> get(code_reviews_path(ctx.slug, ctx.number)) |> json_response(status)
        path = code_reviews_path(ctx.slug, ctx.number, "/" <> review["review_id"])
        assert conn |> get(path) |> json_response(status)
      end
    end
  end

  test "a review changes neither the verdict nor the review packet", ctx do
    before =
      {verdict(ctx.sk_conn, ctx.slug, ctx.number), packet(ctx.sk_conn, ctx.slug, ctx.number)}

    review!(
      ctx,
      code_review(ctx.head, %{"outcome" => "dont_ship", "findings" => [finding("blocker")]})
    )

    assert before ==
             {verdict(ctx.sk_conn, ctx.slug, ctx.number),
              packet(ctx.sk_conn, ctx.slug, ctx.number)}
  end

  describe "the OpenAPI document" do
    setup ctx, do: %{doc: ctx.conn |> get(~p"/api/v1/openapi") |> json_response(200)}

    test "describes the three routes, their statuses and the document", %{doc: doc} do
      base = "/api/v1/projects/{project}/change-requests/{number}/code-reviews"

      for {path, verb, params, statuses} <- [
            {base, "post", ~w(number project),
             ~w(200 201 400 401 403 404 406 408 409 413 415 422)},
            {base, "get", ~w(number project), ~w(200 401 403 404 406 422)},
            {base <> "/{review_id}", "get", ~w(number project review_id),
             ~w(200 401 403 404 406 422)}
          ] do
        operation = doc["paths"][path][verb]
        assert Enum.sort(Enum.map(operation["parameters"], & &1["name"])) == params
        assert Enum.sort(Map.keys(operation["responses"])) == statuses
      end

      schemas = doc["components"]["schemas"]
      request = schemas["CodeReviewRequest"]
      fields = ~w(commit dirty findings format outcome report review_id reviewer)
      assert Enum.sort(request["required"]) == fields
      assert Enum.sort(Map.keys(request["properties"])) == fields
      assert request["additionalProperties"] == false

      finding = schemas["CodeReviewFinding"]
      assert Enum.sort(finding["required"]) == ~w(confidence description severity title)

      assert Enum.sort(Map.keys(finding["properties"])) ==
               ~w(confidence description line path severity suggested_fix title)

      conflict = schemas["CodeReviewConflictResponse"]["properties"]["errors"]["properties"]

      assert conflict["error"]["enum"] ==
               ~w(review_id_conflict change_request_not_active code_review_limit)

      assert doc["info"]["description"] =~ "code-reviews"
    end

    test "lets posted_by be null, and is otherwise a DecisionMaker", %{doc: doc} do
      schemas = doc["components"]["schemas"]
      maker = schemas["DecisionMaker"]

      for name <- ~w(CodeReview CodeReviewSummary) do
        posted_by = schemas[name]["properties"]["posted_by"]
        assert %{"type" => "object", "nullable" => true} = posted_by
        refute Map.has_key?(posted_by, "allOf")

        assert Map.take(posted_by, ~w(required properties)) ==
                 Map.take(maker, ~w(required properties))
      end
    end

    test "matches what the routes take and answer", ctx do
      spec = ApiSpec.spec()
      review = code_review(ctx.head, %{"findings" => three_findings()})
      assert_schema(review, "CodeReviewRequest", spec)
      review!(ctx, review)

      for conn <- [ctx.sk_conn, ctx.pk_conn] do
        assert_schema(%{"data" => reviews(ctx, conn)}, "CodeReviewListResponse", spec)
        shown = %{"data" => read(ctx, review["review_id"], conn)}
        assert_schema(shown, "CodeReviewResponse", spec)
      end

      conflict = post_review(ctx.sk_conn, ctx, Map.put(review, "outcome", "fix_first"))
      assert_schema(json_response(conflict, 409), "CodeReviewConflictResponse", spec)
    end
  end
end
