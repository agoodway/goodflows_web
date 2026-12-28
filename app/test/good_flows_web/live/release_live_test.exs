defmodule GoodFlowsWeb.ReleaseLiveTest do
  use GoodFlowsWeb.ConnCase, async: true

  import GoodFlows.AccountsFixtures
  import GoodFlows.SpryFixtures
  import Phoenix.LiveViewTest

  alias GoodFlows.Caches.ObjectStore.Fake
  alias GoodFlows.Deployments
  alias GoodFlows.Releases
  alias GoodFlowsWeb.ReleaseComponents

  setup :register_and_log_in_user

  setup %{user: user} do
    account = account_fixture()
    account_user_fixture(account, user, :member)
    owner = account_user_fixture(account, user_fixture(%{email: "releaser@example.com"}), :owner)
    {key, _token} = api_key_fixture(owner, %{type: :private})
    project = project_fixture(account, %{slug: "rel"})
    %{account: account, key: key, project: project}
  end

  @commit "a1b2c3d4e5f60718293a4b5c6d7e8f9012345678"

  defp base(ctx), do: "/dashboard/accounts/#{ctx.account.slug}/projects/rel"

  defp file(name, bytes) do
    %{
      "name" => name,
      "size" => byte_size(bytes),
      "sha256" => :sha256 |> :crypto.hash(bytes) |> Base.encode16(case: :lower),
      "content_type" => "application/gzip"
    }
  end

  defp release!(ctx, version, files, opts \\ []) do
    body = %{
      "version" => version,
      "commit" => @commit,
      "notes" => Keyword.get(opts, :notes, ""),
      "files" => Enum.map(files, fn {name, bytes} -> file(name, bytes) end)
    }

    {:ok, created} = Releases.create(ctx.project, ctx.key, body)

    if opts[:publish] do
      for {name, bytes} <- files do
        upload = Enum.find(created.uploads, &(&1.name == name))
        :ok = Fake.put(upload.upload_url, upload.upload_headers, bytes)
      end

      {:ok, release} = Releases.publish(ctx.project, ctx.key, version)
      Releases.get(ctx.project, release.version) |> elem(1)
    else
      created.release
    end
  end

  test "the Releases page lists version, commit, status and file count", ctx do
    {:ok, view, _html} = live(ctx.conn, base(ctx) <> "/releases")
    assert has_element?(view, "#releases-empty")

    published = release!(ctx, "1.0.0", [{"app.tar.gz", "bytes"}], publish: true)
    draft = release!(ctx, "5.0.0", [])

    {:ok, view, _html} = live(ctx.conn, base(ctx) <> "/releases")
    assert has_element?(view, "#release-link-#{published.id}", "1.0.0")
    assert has_element?(view, "#release-commit-#{published.id}", String.slice(@commit, 0, 12))
    assert has_element?(view, "#release-status-#{published.id}", "Published")
    assert has_element?(view, "#release-file-count-#{published.id}", "1")
    assert has_element?(view, "#release-status-#{draft.id}", "Draft")
    assert has_element?(view, "#release-file-count-#{draft.id}", "0")

    {:ok, project_view, _html} = live(ctx.conn, base(ctx))
    assert has_element?(project_view, "#releases-link[href='#{base(ctx)}/releases']")
  end

  test "a published release renders its notes, files and download links", ctx do
    bytes = :crypto.strong_rand_bytes(1024)
    release = release!(ctx, "1.0.0", [{"app.tar.gz", bytes}], notes: "# Hello", publish: true)
    [f] = release.files

    {:ok, view, html} = live(ctx.conn, base(ctx) <> "/releases/1.0.0")
    assert has_element?(view, "#release-notes h1", "Hello")
    assert has_element?(view, "#release-file-#{f.id}", "app.tar.gz")
    assert has_element?(view, "#release-file-size-#{f.id}", "1,024")
    assert has_element?(view, "#release-file-sha256-#{f.id}", f.sha256)

    href = base(ctx) <> "/releases/1.0.0/files/app.tar.gz"
    assert has_element?(view, "#release-file-download-#{f.id}[href='#{href}']")
    refute html =~ Fake.signature()

    conn = get(ctx.conn, href)
    assert conn.status == 302
    [location] = get_resp_header(conn, "location")
    assert location =~ Fake.signature()
    assert location =~ f.object_key
  end

  test "a draft shows no download links and its file does not download", ctx do
    release = release!(ctx, "5.0.0", [{"a.bin", "x"}])
    [f] = release.files

    {:ok, view, _html} = live(ctx.conn, base(ctx) <> "/releases/5.0.0")
    assert has_element?(view, "#release-status", "Draft")
    assert has_element?(view, "#release-file-#{f.id}", "a.bin")
    refute has_element?(view, "#release-file-download-#{f.id}")
    assert has_element?(view, "#release-notes-empty")

    assert get(ctx.conn, base(ctx) <> "/releases/5.0.0/files/a.bin").status == 404
  end

  test "an unknown version goes back to the list", ctx do
    assert {:error, {:live_redirect, %{to: to}}} =
             live(ctx.conn, base(ctx) <> "/releases/nope")

    assert to == base(ctx) <> "/releases"
  end

  test "a non-member is sent to /dashboard", ctx do
    other = account_fixture()
    project_fixture(other, %{slug: "rel"})
    other_base = "/dashboard/accounts/#{other.slug}/projects/rel"

    for path <- [other_base <> "/releases", other_base <> "/releases/1.0.0"] do
      assert {:error, {:redirect, %{to: "/dashboard"}}} = live(ctx.conn, path)
    end

    conn = get(ctx.conn, other_base <> "/releases/1.0.0/files/a.bin")
    assert redirected_to(conn) == "/dashboard"
  end

  defp deploy!(ctx, version, environment, status, external_id \\ nil) do
    {:ok, %{deployment: deployment}} =
      Deployments.start(ctx.project, ctx.key, %{
        "version" => version,
        "environment" => environment,
        "external_id" => external_id
      })

    if status == "in_progress" do
      deployment
    else
      {:ok, finished} =
        Deployments.finish(ctx.project, ctx.key, deployment.id, %{"status" => status})

      finished
    end
  end

  test "a release page lists its deployments with environment, status and time", ctx do
    release!(ctx, "1.0.0", [], publish: true)
    release!(ctx, "1.1.0", [], publish: true)

    {:ok, view, _html} = live(ctx.conn, base(ctx) <> "/releases/1.0.0")
    assert has_element?(view, "#release-deployments-empty")

    prod = deploy!(ctx, "1.0.0", "production", "succeeded")
    staging = deploy!(ctx, "1.0.0", "staging", "failed")
    other = deploy!(ctx, "1.1.0", "qa", "in_progress")

    {:ok, view, _html} = live(ctx.conn, base(ctx) <> "/releases/1.0.0")
    assert has_element?(view, "#deployment-environment-#{prod.id}", "production")
    assert has_element?(view, "#deployment-status-#{prod.id}", "Succeeded")
    assert has_element?(view, "#deployment-time-#{prod.id}")
    assert has_element?(view, "#deployment-environment-#{staging.id}", "staging")
    assert has_element?(view, "#deployment-status-#{staging.id}", "Failed")
    refute has_element?(view, "#deployment-environment-#{other.id}")
  end

  test "a release page shows the external_id of each deployment that has one", ctx do
    release!(ctx, "1.0.0", [], publish: true)
    external_id = String.duplicate("a", 128)
    named = deploy!(ctx, "1.0.0", "production", "in_progress", external_id)
    unnamed = deploy!(ctx, "1.0.0", "staging", "in_progress")

    {:ok, view, _html} = live(ctx.conn, base(ctx) <> "/releases/1.0.0")
    # On a phone, either value would scroll the page sideways if it did not wrap.
    assert has_element?(view, "#release-commit.break-all")
    assert has_element?(view, "#deployment-external-id-#{named.id}.break-all", external_id)
    assert has_element?(view, "#deployment-environment-#{unnamed.id}", "staging")
    refute has_element?(view, "#deployment-external-id-#{unnamed.id}")
    # Only the named deployment has the label, so the other shows no empty line.
    assert view |> render() |> String.split("External ID") |> length() == 2
  end

  test "the project page shows each environment's current version and deployed time", ctx do
    {:ok, view, _html} = live(ctx.conn, base(ctx))
    assert has_element?(view, "#environments-empty")

    release!(ctx, "1.0.0", [], publish: true)
    release!(ctx, "1.1.0", [], publish: true)
    deploy!(ctx, "1.0.0", "production", "succeeded")
    deploy!(ctx, "1.1.0", "production", "in_progress")
    deploy!(ctx, "1.0.0", "staging", "failed")

    {:ok, view, _html} = live(ctx.conn, base(ctx))

    assert has_element?(
             view,
             "#environment-name-#{ReleaseComponents.environment_dom_id("production")}",
             "production"
           )

    assert has_element?(
             view,
             "#environment-version-#{ReleaseComponents.environment_dom_id("production")}",
             "1.0.0"
           )

    assert has_element?(
             view,
             "#environment-deployed-at-#{ReleaseComponents.environment_dom_id("production")}"
           )

    assert has_element?(
             view,
             "#environment-name-#{ReleaseComponents.environment_dom_id("staging")}",
             "staging"
           )

    assert has_element?(
             view,
             "#environment-version-#{ReleaseComponents.environment_dom_id("staging")}",
             "None"
           )

    refute has_element?(
             view,
             "#environment-deployed-at-#{ReleaseComponents.environment_dom_id("staging")}"
           )
  end
end
