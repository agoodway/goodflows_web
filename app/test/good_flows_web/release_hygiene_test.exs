defmodule GoodFlowsWeb.ReleaseHygieneTest do
  # Changes the global Logger level and object store config.
  use GoodFlowsWeb.ConnCase, async: false

  import ExUnit.CaptureLog
  import GoodFlows.ChangeRequestFixtures, only: [post_json: 3]
  import GoodFlows.SpryFixtures

  alias GoodFlows.Caches.ObjectStore
  alias GoodFlows.Caches.ObjectStore.Fake
  alias GoodFlows.Releases.Release
  alias GoodFlows.Repo

  setup :api_setup

  setup ctx do
    %{project: project_fixture(ctx.account, %{"slug" => "rel-hygiene"})}
  end

  @path "/api/v1/projects/rel-hygiene/releases"
  @commit String.duplicate("c", 40)

  defp file(name, bytes) do
    %{
      "name" => name,
      "size" => byte_size(bytes),
      "sha256" => :sha256 |> :crypto.hash(bytes) |> Base.encode16(case: :lower),
      "content_type" => "application/octet-stream"
    }
  end

  defp at_debug(fun) do
    previous = Logger.level()
    Logger.configure(level: :debug)

    try do
      capture_log([level: :debug], fun)
    after
      Logger.configure(level: previous)
    end
  end

  test "create, retry, publish and download at :debug never log a presigned URL", ctx do
    bytes = "release bytes"
    body = %{"version" => "1.0.0", "commit" => @commit, "files" => [file("app.bin", bytes)]}

    log =
      at_debug(fn ->
        created = ctx.sk_conn |> post_json(@path, body) |> json_response(201)
        [upload] = created["data"]["uploads"]
        assert upload["upload_url"] =~ Fake.signature()
        ctx.sk_conn |> post_json(@path, body) |> json_response(200)
        :ok = Fake.put(upload["upload_url"], upload["upload_headers"], bytes)
        ctx.sk_conn |> post_json(@path <> "/1.0.0/publish", %{}) |> json_response(200)

        conn = ctx.pk_conn |> get(@path <> "/1.0.0/files/app.bin")
        assert [location] = get_resp_header(conn, "location")
        assert location =~ Fake.signature()
        send(self(), {:sentry, Sentry.Context.get_all()})
      end)

    assert log =~ "POST #{@path}"
    assert log =~ "GET #{@path}/1.0.0/files/app.bin"
    refute log =~ Fake.signature()
    refute log =~ "fake-object-store.invalid"
    assert_received {:sentry, sentry}
    refute inspect(sentry) =~ Fake.signature()
  end

  describe "without a bucket" do
    setup do
      original = ObjectStore.config()
      Application.put_env(:good_flows, ObjectStore, Keyword.put(original, :bucket, nil))
      on_exit(fn -> Application.put_env(:good_flows, ObjectStore, original) end)
    end

    test "a release with files is 503 and stores nothing; one without files is 201", ctx do
      with_file = %{"version" => "1.0.0", "commit" => @commit, "files" => [file("a", "x")]}
      assert ctx.sk_conn |> post_json(@path, with_file) |> json_response(503)
      assert Repo.aggregate(Release, :count) == 0

      assert %{"data" => %{"uploads" => []}} =
               ctx.sk_conn
               |> post_json(@path, %{with_file | "files" => []})
               |> json_response(201)

      assert ctx.sk_conn |> post_json(@path <> "/1.0.0/publish", %{}) |> json_response(200)
    end
  end
end
