defmodule GoodFlowsWeb.PublicControllerTest do
  use GoodFlowsWeb.ConnCase, async: false

  import ExUnit.CaptureLog
  import GoodFlows.SpryFixtures

  alias GoodFlows.AccountsFixtures
  alias GoodFlows.Caches.ObjectStore
  alias GoodFlows.Caches.ObjectStore.Fake
  alias GoodFlows.Deployments
  alias GoodFlows.Releases
  alias GoodFlows.Releases.Release
  alias GoodFlows.Repo

  @commit String.duplicate("0", 40)
  @notes "## First\n\n<script>alert(1)</script>\n\n[site](https://example.org) [bad](javascript:alert(1)) [relative](/private) ![no](//host)"
  @metadata %{
    "slug" => "pub-cli",
    "name" => "Pub CLI & <tools>",
    "description" => "Command line tool",
    "install_command" => "curl https://example.org/setup | sh",
    "homepage_url" => "https://example.org/home",
    "repository_url" => "https://git.example.org/cli"
  }

  setup :api_setup

  setup ctx do
    project = project_fixture(ctx.account, Map.put(@metadata, "visibility", "public"))
    project_fixture(ctx.account, %{slug: "private-tool"})
    root = "/p/#{ctx.account.slug}"
    page = root <> "/pub-cli"
    %{project: project, root: root, page: page, releases: page <> "/releases"}
  end

  defp draft(ctx, version, files, notes) do
    body = %{
      "version" => version,
      "commit" => @commit,
      "notes" => notes,
      "files" => Enum.map(files, &file/1)
    }

    {:ok, result} = Releases.create(ctx.project, ctx.sk_key, body)
    for up <- result.uploads, do: :ok = Fake.put(up.upload_url, up.upload_headers, bytes(up.name))
    result.release
  end

  defp bytes("app.zip"), do: "zip fixture"
  defp bytes(name), do: :crypto.hash(:sha512, name)

  defp file(name),
    do: %{
      "name" => name,
      "size" => byte_size(bytes(name)),
      "sha256" => Base.encode16(:crypto.hash(:sha256, bytes(name)), case: :lower),
      "content_type" => if(name == "app.zip", do: "application/zip", else: "application/gzip")
    }

  defp publish(ctx, version, files \\ [], notes \\ "") do
    draft(ctx, version, files, notes)
    {:ok, release} = Releases.publish(ctx.project, ctx.sk_key, version)
    release
  end

  defp populate(ctx) do
    first = publish(ctx, "1.0.0", ["one.gz"], @notes)
    latest = publish(ctx, "1.1.0", ["two.gz", "app.zip"], "## Second")
    draft(ctx, "1.2.0-draft", ["draft.bin"], "")

    {:ok, %{deployment: dep}} =
      Deployments.start(ctx.project, ctx.sk_key, %{
        "version" => latest.version,
        "environment" => "production",
        "external_id" => "coordinator-deploy:1"
      })

    {:ok, _} = Deployments.finish(ctx.project, ctx.sk_key, dep.id, %{"status" => "succeeded"})
    %{first: first, latest: latest}
  end

  defp absolute(path), do: GoodFlowsWeb.Endpoint.url() <> path

  defp summary(ctx, r),
    do: %{
      "version" => r.version,
      "commit" => @commit,
      "file_count" => r.file_count,
      "published_at" => DateTime.to_iso8601(r.published_at),
      "url" =>
        absolute(
          ctx.releases <>
            "/" <> if(r.version == "latest", do: "by-version/latest", else: r.version)
        )
    }

  defp detail(ctx, r) do
    data = Map.delete(summary(ctx, r), "file_count")

    files =
      for f <- r.files,
          do: Map.put(file(f.name), "download_url", data["url"] <> "/files/" <> f.name)

    Map.merge(data, %{"files" => files, "notes" => r.notes})
  end

  defp header(conn, key), do: conn |> get_resp_header(key) |> Enum.join(", ")
  defp request(path, accept), do: build_conn() |> put_req_header("accept", accept) |> get(path)
  defp fetch(path), do: get(build_conn(), path)
  defp json(path), do: path |> request("application/json") |> json_response(200)

  defp xml_value(node, path) do
    {:xmlObj, :string, value} = :xmerl_xpath.string(~c"string(#{path})", node)
    List.to_string(value)
  end

  defp front(body) do
    ["", yaml, _] = String.split(body, "---\n", parts: 3)
    YamlElixir.read_from_string!(yaml)
  end

  defp public_only(body, ctx) do
    for private <- [
          ctx.account.name,
          "private-tool",
          "1.2.0-draft",
          "draft.bin",
          "production",
          "coordinator-deploy:1",
          "X-Amz-",
          Fake.signature(),
          "fake-object-store.invalid",
          ctx.project.id
        ] do
      refute body =~ private
    end
  end

  def query_sent(_event, _measurements, _metadata, pid) when pid == self(),
    do: send(pid, :public_query)

  def query_sent(_, _, _, _), do: :ok

  defp watch_queries do
    id = make_ref()
    :ok = :telemetry.attach(id, [:good_flows, :repo, :query], &__MODULE__.query_sent/4, self())
    on_exit(fn -> :telemetry.detach(id) end)
  end

  test "the account index has a bounded query count with many public projects", ctx do
    for _ <- 1..10, do: project_fixture(ctx.account, %{visibility: "public"})
    watch_queries()
    assert length(json(ctx.root)["data"]["projects"]) == 11
    assert_received :public_query
    assert_received :public_query
    refute_received :public_query
  end

  test "active accounts with no public projects show the same empty state with or without private projects",
       ctx do
    path = "/p/#{ctx.other_account.slug}"

    main = fn ->
      path
      |> fetch()
      |> html_response(200)
      |> LazyHTML.from_document()
      |> LazyHTML.query("main")
      |> LazyHTML.to_html()
    end

    html = main.()
    markdown = request(path, "text/markdown") |> response(200)
    assert String.ends_with?(String.trim_trailing(markdown), "## Projects")
    empty = json(path)
    project_fixture(ctx.other_account, %{slug: "private-tool"})
    assert empty == json(path)
    assert html == main.()
    assert markdown == response(request(path, "text/markdown"), 200)

    assert empty == %{
             "data" => %{"account" => %{"slug" => ctx.other_account.slug}, "projects" => []}
           }

    assert fetch(path) |> html_response(200) =~ "No public projects"

    for type <- ~w(text/html text/markdown application/json) do
      body = request(path, type) |> response(200)
      refute body =~ "private-tool"
      refute body =~ ctx.other_account.name
    end
  end

  describe "published releases" do
    setup :populate

    test "account index includes only public projects by slug, with a summary when published",
         ctx do
      project_fixture(ctx.account, %{slug: "alpha", visibility: "public"})
      project_fixture(ctx.other_account, %{slug: "outside", visibility: "public"})

      for type <- ~w(text/html text/markdown application/json) do
        conn = request(ctx.root, type)
        assert header(conn, "cache-control") == "no-cache"
        assert header(conn, "vary") == "Accept"
        body = response(conn, 200)
        public_only(body, ctx)
        refute body =~ "outside"

        for value <- [
              "alpha",
              "pub-cli",
              "Pub CLI",
              "Command line tool",
              @commit,
              "1.1.0",
              absolute(ctx.releases <> "/1.1.0")
            ],
            do: assert(body =~ value)
      end

      assert front(request(ctx.root, "text/markdown").resp_body) == %{
               "type" => "account",
               "account" => ctx.account.slug,
               "canonical_url" => absolute(ctx.root),
               "json_url" => absolute(ctx.root <> "?format=json")
             }

      alpha = %{
        "slug" => "alpha",
        "description" => nil,
        "name" => nil,
        "homepage_url" => nil,
        "install_command" => nil,
        "repository_url" => nil,
        "latest_release" => nil,
        "url" => absolute(ctx.root <> "/alpha")
      }

      cli =
        Map.merge(@metadata, %{
          "url" => absolute(ctx.page),
          "latest_release" => summary(ctx, ctx.latest)
        })

      assert json(ctx.root) == %{
               "data" => %{"account" => %{"slug" => ctx.account.slug}, "projects" => [alpha, cli]}
             }
    end

    test "project metadata and latest files plus recent summaries in every format", ctx do
      expected =
        Map.merge(@metadata, %{
          "url" => absolute(ctx.page),
          "releases_url" => absolute(ctx.releases),
          "atom_url" => absolute(ctx.releases <> ".atom"),
          "latest_release" => detail(ctx, ctx.latest),
          "recent_releases" => [summary(ctx, ctx.latest), summary(ctx, ctx.first)],
          "account" => %{"slug" => ctx.account.slug}
        })

      assert json(ctx.page) == %{"data" => expected}

      for format <- ~w(html md json) do
        body = fetch(ctx.page <> "?format=" <> format) |> response(200)
        public_only(body, ctx)

        for value <- [
              "Pub CLI",
              @metadata["description"],
              @metadata["repository_url"],
              @metadata["homepage_url"],
              @metadata["install_command"],
              "Second",
              absolute(ctx.releases <> "/1.1.0/files/two.gz"),
              "application/gzip",
              file("app.zip")["sha256"],
              ctx.releases <> ".atom"
            ],
            do: assert(body =~ value)
      end

      html = fetch(ctx.page).resp_body
      urls = for version <- ["1.1.0", "1.0.0"], do: absolute(ctx.releases <> "/" <> version)

      assert html
             |> LazyHTML.from_document()
             |> LazyHTML.query("main section ol li a")
             |> LazyHTML.attribute("href") == urls

      [_, recent] = String.split(fetch(ctx.page <> "?format=md").resp_body, "## Recent releases")

      assert Regex.scan(~r/^- \[.*?\]\((.*?)\)/m, recent, capture: :all_but_first) ==
               Enum.map(urls, &[&1])

      assert html =~ ~s(phx-hook="GoodFlowsWeb.CoreComponents.CopyButton")
      assert html =~ ~s(data-copy-value="#{@metadata["install_command"]}")
      assert html =~ ctx.releases <> "/latest"

      assert %{"type" => "project", "project" => "pub-cli"} =
               front(fetch(ctx.page <> "?format=md").resp_body)
    end

    test "release detail and latest share a canonical, allowlisted detail with sorted files",
         ctx do
      for r <- [ctx.first, ctx.latest] do
        path = ctx.releases <> "/" <> r.version
        assert json(path) == %{"data" => detail(ctx, r)}
        md = request(path, "text/markdown").resp_body

        assert front(md) == %{
                 "type" => "release",
                 "project" => "pub-cli",
                 "account" => ctx.account.slug,
                 "version" => r.version,
                 "commit" => @commit,
                 "published_at" => DateTime.to_iso8601(r.published_at),
                 "canonical_url" => absolute(path),
                 "json_url" => absolute(path <> "?format=json")
               }

        assert md =~ r.notes
        html = fetch(path) |> html_response(200)
        public_only(md, ctx)
        public_only(html, ctx)
        rows = html |> LazyHTML.from_document() |> LazyHTML.query("#release-files tr")
        assert Enum.count(rows) == length(r.files)
        assert md =~ "| Name | Size (bytes) | SHA256 | Content type | Download |"

        for {row, f} <- Enum.zip(rows, r.files) do
          url = absolute(path <> "/files/" <> f.name)
          assert md =~ "| #{f.name} | #{f.size} | #{f.sha256} | #{f.content_type} | <#{url}> |"
          assert row |> LazyHTML.query("a") |> LazyHTML.attribute("href") == [url]

          [name, size, digest] =
            row |> LazyHTML.query("td") |> Enum.map(&String.trim(LazyHTML.text(&1)))

          assert name =~ f.name
          assert name =~ f.content_type
          assert size == to_string(f.size)
          assert digest == f.sha256
        end
      end

      html = fetch(ctx.releases <> "/1.0.0").resp_body
      assert html =~ "<h2>First</h2>"
      assert html =~ ~s(href="https://example.org")

      for unsafe <- ["<script>alert", "javascript:", ~s(href="/private"), ~s(src="//host")],
          do: refute(html =~ unsafe)

      latest = ctx.releases <> "/latest"
      target = ctx.releases <> "/1.1.0"
      assert redirected_to(fetch(latest), 302) == target

      for type <- ~w(application/json text/markdown) do
        conn = request(latest, type)
        assert response(conn, 200) == request(target, type).resp_body
        assert header(conn, "content-location") == absolute(target)
      end
    end

    test "release list keysets and explicit limits survive discovery and pagination", ctx do
      path = ctx.releases <> "?limit=1"
      assert %{"data" => [latest], "next_cursor" => cursor} = json(path)
      assert latest == summary(ctx, ctx.latest)
      assert is_binary(cursor)
      next = path <> "&cursor=" <> cursor
      assert json(next) == %{"data" => [summary(ctx, ctx.first)], "next_cursor" => nil}
      md = request(path, "text/markdown").resp_body
      meta = front(md)
      assert meta["type"] == "releases"
      assert meta["next_cursor"] == cursor
      assert md =~ meta["next_url"]

      for link <- [meta["next_url"], front(request(next, "text/markdown").resp_body)["json_url"]] do
        assert URI.decode_query(URI.parse(link).query) |> Map.take(~w(limit cursor)) == %{
                 "limit" => "1",
                 "cursor" => cursor
               }
      end

      html = fetch(path).resp_body
      assert html =~ cursor
      assert html =~ "limit=1"

      for body <- [html, md] do
        assert body =~ absolute(ctx.releases <> "/1.1.0")
        refute body =~ "1.0.0"
        public_only(body, ctx)
      end

      conn = fetch(next)

      for format <- ~w(md json) do
        assert header(conn, "link") =~ "format=" <> format
        assert header(conn, "link") =~ cursor
        assert header(conn, "link") =~ "limit=1"
      end
    end

    test "Atom parses, escapes sanitized HTML, and links files instead of signing", ctx do
      path = ctx.releases <> ".atom"
      conn = request(path, "image/png")
      xml = response(conn, 200)
      assert xml == fetch(path <> "?format=json").resp_body
      assert header(conn, "content-type") == "application/atom+xml; charset=utf-8"
      assert header(conn, "cache-control") == "no-cache"
      public_only(xml, ctx)
      {feed, []} = :xmerl_scan.string(:binary.bin_to_list(xml), namespace_conformant: true)
      assert xml =~ ~s(xmlns="http://www.w3.org/2005/Atom")
      assert xml =~ "<name>#{ctx.account.slug}</name>"
      assert xml =~ "Pub CLI &amp; &lt;tools&gt;"
      assert xml =~ ~r/1\.1\.0.*1\.0\.0/s
      assert xml =~ ~r/<summary[^>]*>[^<]*#{@commit}/
      assert xml =~ "&lt;h2&gt;First&lt;/h2&gt;"
      refute xml =~ "javascript:"
      refute xml =~ "<script>"

      [newest, first] = :xmerl_xpath.string(~c"/feed/entry", feed)
      assert xml_value(first, "content") =~ "<h2>First</h2>"
      assert xml_value(newest, "content") =~ "<h2>Second</h2>"

      for {entry, r} <- [{first, ctx.first}, {newest, ctx.latest}] do
        path =
          absolute(
            ctx.releases <>
              "/" <> if(r.version == "latest", do: "by-version/latest", else: r.version)
          )

        assert xml_value(entry, "id") == path
        assert xml_value(entry, "published") == DateTime.to_iso8601(r.published_at)
        assert xml_value(entry, "content/@type") == "html"
        refute xml_value(entry, "content") =~ ~r/<script|javascript:/i
        enclosures = :xmerl_xpath.string(~c"link[@rel='enclosure']", entry)
        assert length(enclosures) == length(r.files)

        for {link, f} <- Enum.zip(enclosures, r.files) do
          assert xml_value(link, "@href") == "#{path}/files/#{f.name}"
          assert xml_value(link, "@length") == to_string(f.size)
          assert xml_value(link, "@type") == f.content_type
        end
      end
    end

    test "each redirect signs only the selected file, with attachment disposition, and logs nothing signed",
         ctx do
      assert fetch(ctx.releases <> "/latest/files/one.gz").status == 404
      previous = Logger.level()
      Logger.configure(level: :debug)
      on_exit(fn -> Logger.configure(level: previous) end)

      log =
        capture_log([level: :debug], fn ->
          for {version, name} <- [{"1.0.0", "one.gz"}, {"latest", "two.gz"}] do
            conn = fetch(ctx.releases <> "/#{version}/files/#{name}")
            assert response(conn, 302) == ""
            assert header(conn, "cache-control") == "no-store"
            location = URI.parse(header(conn, "location"))
            params = URI.decode_query(location.query)
            assert params["X-Amz-Signature"] == Fake.signature()
            assert params["response-content-disposition"] == ~s(attachment; filename="#{name}")

            assert {:ok, data} = Fake.get(header(conn, "location"))
            assert byte_size(data) == 64

            assert Base.encode16(:crypto.hash(:sha256, data), case: :lower) ==
                     file(name)["sha256"]
          end
        end)

      assert log =~ "GET #{ctx.releases}/latest/files/two.gz"
      refute log =~ "X-Amz-Signature"
      refute log =~ Fake.signature()
    end

    test "one fixed-window budget per client across latest, named and missing downloads", ctx do
      clients =
        for {ip, name, status} <- [
              {"203.0.113.10", "app.zip", 302},
              {"203.0.113.11", "absent", 404}
            ] do
          conn = put_req_header(build_conn(), "x-forwarded-for", ip)

          for i <- 1..60 do
            version = if rem(i, 2) == 0, do: "latest", else: "1.1.0"
            assert get(conn, ctx.releases <> "/#{version}/files/#{name}").status == status
          end

          conn
        end

      watch_queries()

      for conn <- clients do
        limited = get(conn, "/p/unknown/missing/releases/v1/files/bin")
        refute_received :public_query
        assert text_response(limited, 429)
        assert header(limited, "cache-control") == "no-store"
        assert String.to_integer(header(limited, "retry-after")) in 1..60
      end
    end

    test "unconfigured storage precedes lookup and a failed presign leaks no settings", ctx do
      config = ObjectStore.config()
      on_exit(fn -> Application.put_env(:good_flows, ObjectStore, config) end)
      Application.put_env(:good_flows, ObjectStore, Keyword.delete(config, :bucket))
      watch_queries()

      for version <- ~w(latest 1.1.0) do
        conn = fetch("/p/unknown/missing/releases/#{version}/files/bin")
        assert text_response(conn, 503)
        assert header(conn, "cache-control") == "no-store"
      end

      refute_received :public_query
      Application.put_env(:good_flows, ObjectStore, Keyword.put(config, :adapter, __MODULE__))
      conn = fetch(ctx.releases <> "/latest/files/app.zip")
      refute text_response(conn, 503) =~ "private-setting"
      assert header(conn, "cache-control") == "no-store"
    end
  end

  def presign_get(_, _), do: raise("private-setting")

  test "literal latest has stable detail and file URLs before and after a newer release", ctx do
    selector = ctx.releases <> "/latest"
    literal = ctx.releases <> "/by-version/latest"
    file = literal <> "/files/legacy.gz"
    assert fetch(literal).status == 404
    assert header(fetch(file), "cache-control") == "no-store"

    publish(ctx, "legacy", ["legacy.gz"])
    |> Ecto.Changeset.change(version: "latest")
    |> Repo.update!()

    assert redirected_to(fetch(selector), 302) == literal
    assert fetch(literal).status == 200

    for type <- ~w(application/json text/markdown) do
      conn = request(selector, type)
      assert header(conn, "content-location") == absolute(literal)
      assert response(conn, 200) =~ absolute(file)
    end

    publish(ctx, "next")
    assert redirected_to(fetch(selector), 302) == ctx.releases <> "/next"
    assert fetch(selector <> "/files/legacy.gz").status == 404
    assert json(literal)["data"]["version"] == "latest"
    assert fetch(ctx.releases <> ".atom").resp_body =~ absolute(file)
    assert fetch(ctx.page).resp_body =~ absolute(literal)
    assert {:ok, data} = Fake.get(header(fetch(file), "location"))
    assert data == bytes("legacy.gz")
  end

  test "invalid overrides negotiate errors and unsupported Accept falls back to plain text",
       ctx do
    for type <- ~w(application/json text/markdown text/html) do
      conn = request(ctx.page <> "?format=bad", type)
      assert conn.status == 400
      assert header(conn, "content-type") =~ type
    end

    for {query, status} <- [{"?format=bad", 400}, {"", 406}] do
      conn = request(ctx.page <> query, "image/png")
      assert conn.status == status
      assert header(conn, "content-type") == "text/plain; charset=utf-8"
    end
  end

  test "published order wins over creation order and a legacy latest, ties use descending id, with caps",
       ctx do
    now = DateTime.utc_now()

    releases =
      for i <- 1..52 do
        Repo.insert!(%Release{
          version: if(i == 1, do: "latest", else: "v#{i}"),
          project_id: ctx.project.id,
          commit: @commit,
          digest: <<1>>,
          file_count: 0,
          status: "published",
          published_at: DateTime.add(now, if(i in [2, 3], do: 60, else: 0))
        })
      end

    ordered =
      Enum.sort_by(releases, &{DateTime.to_unix(&1.published_at, :microsecond), &1.id}, :desc)

    expected = Enum.map(ordered, &summary(ctx, &1))
    assert json(ctx.releases)["data"] == Enum.take(expected, 50)
    assert json(ctx.releases <> "?limit=200")["data"] == expected
    assert json(ctx.page)["data"]["recent_releases"] == Enum.take(expected, 5)

    assert json(ctx.root)["data"]["projects"] |> hd() |> Map.fetch!("latest_release") ==
             hd(expected)

    assert json(ctx.releases <> "/latest")["data"] == detail(ctx, %{hd(ordered) | files: []})
    cursor = json(ctx.releases <> "?limit=1")["next_cursor"]

    assert json(ctx.releases <> "?cursor=" <> cursor <> "&limit=1")["data"] == [
             Enum.at(expected, 1)
           ]

    feed = fetch(ctx.releases <> ".atom").resp_body
    assert length(Regex.scan(~r/<entry>/, feed)) == 50
    assert feed =~ "<id>#{hd(expected)["url"]}</id>"
  end

  test "empty project and feed do not invent a release", ctx do
    assert %{"latest_release" => nil, "recent_releases" => []} = json(ctx.page)["data"]
    refute fetch(ctx.page).resp_body =~ "/releases/latest"
    xml = fetch(ctx.releases <> ".atom").resp_body
    assert xml =~ "<updated>#{DateTime.to_iso8601(ctx.project.updated_at)}</updated>"
    refute xml =~ "<entry>"
  end

  test "content negotiation weights, wildcards, exclusions and overrides", ctx do
    for {accept, format} <- [
          {"*/*", "text/html"},
          {"application/json, text/markdown, text/html", "text/html"},
          {"application/json, text/markdown", "text/markdown"},
          {"text/html;q=0,*/*", "text/markdown"},
          {"application/json;q=0.6,text/*;q=0.5", "application/json"},
          {"text/html;q=0.1,text/markdown;q=0.9", "text/markdown"},
          {"text/*;q=0,*/*", "application/json"},
          {"text/html;charset=utf-8;q=0,text/html;q=1,text/markdown;q=0.8", "text/markdown"},
          {"application/json;q=1.,text/html;q=0.5", "application/json"}
        ] do
      conn = request(ctx.page, accept)
      assert header(conn, "content-type") == format <> "; charset=utf-8"
      assert header(conn, "vary") == "Accept"
      assert header(conn, "cache-control") == "no-cache"
    end

    for format <- ~w(md markdown) do
      conn = request(ctx.page <> "?format=" <> format, "text/html")
      assert conn.status == 200
      assert header(conn, "vary") == "Accept"
      assert header(conn, "content-type") == "text/markdown; charset=utf-8"
    end

    assert request(ctx.page <> "?format=json", "image/png") |> json_response(200)
    assert request(ctx.page <> "?format=html", "application/json") |> html_response(200)
  end

  test "HTML advertises matching alternate links in head, headers and footer", ctx do
    publish(ctx, "1.0")

    for path <- [ctx.root, ctx.page, ctx.releases, ctx.releases <> "/1.0"],
        conn <- [fetch(path), request(path, "*/*")] do
      assert header(conn, "vary") == "Accept"
      doc = conn |> html_response(200) |> LazyHTML.from_document()

      alternates =
        [path <> "?format=md", path <> "?format=json"] ++
          if(path == ctx.root, do: [], else: [ctx.releases <> ".atom"])

      for alt <- alternates do
        assert header(conn, "link") =~ "<#{absolute(alt)}>"

        assert absolute(alt) in (doc
                                 |> LazyHTML.query("head link[rel=alternate]")
                                 |> LazyHTML.attribute("href"))

        assert absolute(alt) in (doc |> LazyHTML.query("footer a") |> LazyHTML.attribute("href"))
      end
    end
  end

  test "bad formats and paging inputs are rejected before lookup, including for private projects",
       ctx do
    watch_queries()

    for path <- [ctx.releases, ctx.root <> "/private-tool/releases", "/p/unknown/no/releases"] do
      for {suffix, accept, status} <- [
            {"?format=xml&limit=0", "image/png", 400},
            {"?format=", "text/html", 400},
            {"?limit=0", "image/png", 406},
            {"", "*/*;q=0", 406},
            {"?limit=201", "text/markdown", 422}
          ] do
        conn = request(path <> suffix, accept)
        assert conn.status == status
        assert header(conn, "vary") == "Accept"
      end

      for {key, value} <- [
            {"limit", "0"},
            {"limit", "bogus"},
            {"cursor", "bogus"},
            {"cursor", ""}
          ] do
        assert %{"errors" => %{^key => [_ | _]}} =
                 request(path <> "?#{key}=#{value}", "application/json") |> json_response(422)
      end
    end

    refute_received :public_query
  end

  test "public layout has independent nonces and no session, CSRF token, or viewer identity",
       ctx do
    viewer = AccountsFixtures.user_fixture() |> AccountsFixtures.set_password()

    signed_in =
      post(build_conn(), "/users/log-in", %{
        "user" => %{"email" => viewer.email, "password" => AccountsFixtures.valid_user_password()}
      })

    assert signed_in.resp_cookies["_good_flows_key"]
    conn = signed_in |> recycle() |> get(ctx.page)
    refute conn.private[:plug_session_fetch] == :done
    body = html_response(conn, 200)
    refute body =~ viewer.email
    refute body =~ "csrf-token"
    refute body =~ "data-phx-session"
    assert get_resp_header(conn, "set-cookie") == []

    for key <- ~w(x-frame-options x-content-type-options referrer-policy),
        do: assert(header(conn, key) != "")

    csp = header(conn, "content-security-policy")
    assert csp =~ "frame-ancestors 'none'"
    assert csp =~ "img-src 'self' https: data:"
    refute csp =~ "fake-object-store"
    [_, nonce] = Regex.run(~r/'nonce-([^']+)'/, csp)
    assert body =~ ~s(nonce="#{nonce}")
    refute header(fetch(ctx.page), "content-security-policy") =~ nonce
  end

  test "all hidden or missing resources have identical 404s by representation", ctx do
    empty = ctx.root <> "/empty/releases/latest"
    project_fixture(ctx.account, %{slug: "empty", visibility: "public"})
    draft(ctx, "draft", ["draft.bin"], "")
    expired = draft(ctx, "old", [], "")

    Repo.update!(
      Ecto.Changeset.change(expired, expires_at: DateTime.add(DateTime.utc_now(), -10))
    )

    publish(ctx, "1")
    Repo.update!(Ecto.Changeset.change(ctx.other_account, status: :suspended))

    for type <- ~w(text/html application/json text/markdown) do
      missing = request("/p/unknown", type)
      body = response(missing, 404)
      assert header(missing, "content-type") == type <> "; charset=utf-8"

      if type == "application/json",
        do: assert(%{"errors" => %{"detail" => _}} = Jason.decode!(body))

      for path <- [
            "/p/Invalid_Slug",
            "/p/#{ctx.other_account.slug}",
            ctx.root <> "/Bad",
            ctx.root <> "/private-tool",
            ctx.root <> "/absent",
            ctx.releases <> "/draft",
            ctx.releases <> "/old",
            ctx.releases <> "/unknown",
            empty
          ] do
        conn = request(path, type)
        assert response(conn, 404) == body
        assert header(conn, "vary") == "Accept"
        assert header(conn, "cache-control") == "no-cache"
      end
    end

    for path <- [
          ctx.root <> "/private-tool/releases.atom",
          ctx.releases <> "/draft/files/draft.bin",
          ctx.releases <> "/1/files/absent",
          empty <> "/files/missing"
        ] do
      assert text_response(fetch(path <> "?format=json"), 404) ==
               text_response(fetch("/p/no/tool/releases.atom"), 404)
    end
  end

  describe "an archived public project" do
    setup :populate

    @archived_routes [
      "",
      "/releases",
      "/releases/1.1.0",
      "/releases/latest",
      "/releases.atom",
      "/releases/1.1.0/files/two.gz",
      "/releases/latest/files/two.gz"
    ]

    defp answer(path, type) do
      conn = request(path, type)
      body = Regex.replace(~r/nonce(-|=")[A-Za-z0-9+\/=_-]+/, conn.resp_body, "nonce")

      headers =
        for key <-
              ~w(content-type cache-control vary x-frame-options x-content-type-options referrer-policy),
            do: {key, header(conn, key)}

      location = conn |> header("location") |> String.split("?") |> hd()
      {conn.status, body, headers, location}
    end

    defp answers(ctx, project) do
      for rest <- @archived_routes, type <- ~w(text/html application/json text/markdown) do
        {rest, type, answer(ctx.root <> "/" <> project <> rest, type)}
      end
    end

    defp listed(ctx) do
      for type <- ~w(text/html text/markdown application/json),
          do: {type, request(ctx.root, type) |> response(200) =~ "pub-cli"}
    end

    test "leaves the account page and answers a private project's 404 until unarchived", ctx do
      before = answers(ctx, "pub-cli")
      assert Enum.all?(before, fn {_, _, {status, _, _, _}} -> status in [200, 302] end)
      assert Enum.all?(listed(ctx), &elem(&1, 1))

      {:ok, archived} = GoodFlows.Projects.archive_project(ctx.account, ctx.project)
      assert archived.visibility == :public

      assert Enum.all?(listed(ctx), &(not elem(&1, 1)))
      assert [] == for(p <- json(ctx.root)["data"]["projects"], p["slug"] == "pub-cli", do: p)

      private = answers(ctx, "private-tool")

      for {{rest, type, got}, {rest, type, expected}} <-
            Enum.zip(answers(ctx, "pub-cli"), private) do
        assert elem(expected, 0) == 404
        assert got == expected, "#{rest} as #{type} differs from a private project's 404"
      end

      {:ok, _} = GoodFlows.Projects.unarchive_project(ctx.account, archived)
      assert Enum.all?(listed(ctx), &elem(&1, 1))
      assert answers(ctx, "pub-cli") == before
    end
  end

  describe "a renamed account" do
    test "redirects every old public URL, keeping the path and query", ctx do
      publish(ctx, "1.0", ["app.zip"])
      old = ctx.account.slug
      {:ok, _} = GoodFlows.Accounts.rename_account(ctx.account, old <> "-new")

      for rest <- [
            "",
            "/pub-cli",
            "/pub-cli?format=json",
            "/pub-cli/releases?limit=1&format=md",
            "/pub-cli/releases.atom",
            "/pub-cli/releases/latest",
            "/pub-cli/releases/1.0",
            "/pub-cli/releases/latest/files/app.zip",
            "/pub-cli/releases/1.0/files/app.zip"
          ] do
        conn = get(build_conn(), "/p/#{old}#{rest}")
        assert conn.status == 301, "#{rest} answered #{conn.status}"
        assert get_resp_header(conn, "location") == ["/p/#{old}-new#{rest}"]
      end

      conn = get(build_conn(), "/p/#{old}-new/pub-cli?format=json")
      assert json_response(conn, 200)["data"]["account"]["slug"] == old <> "-new"
    end

    test "does not redirect once suspended", ctx do
      {:ok, renamed} =
        GoodFlows.Accounts.rename_account(ctx.account, ctx.account.slug <> "-new")

      renamed |> Ecto.Changeset.change(status: :suspended) |> Repo.update!()
      assert get(build_conn(), ctx.root).status == 404
    end
  end
end
