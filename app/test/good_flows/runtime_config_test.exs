defmodule GoodFlows.RuntimeConfigTest do
  use ExUnit.Case, async: false

  test "PHX_HOST builds https magic-link URLs without localhost" do
    original = %{
      "PHX_HOST" => System.get_env("PHX_HOST"),
      "PHX_SCHEME" => System.get_env("PHX_SCHEME"),
      "PHX_URL_PORT" => System.get_env("PHX_URL_PORT"),
      "PORT" => System.get_env("PORT")
    }

    try do
      System.put_env("PHX_HOST", "demo-bn4gb.sprites.app")
      System.put_env("PHX_SCHEME", "https")
      System.put_env("PHX_URL_PORT", "443")
      System.delete_env("PORT")

      {config, _imports} =
        Config.Reader.read_imports!("config/runtime.exs", env: :dev, target: :host)

      url = get_in(config, [:good_flows, GoodFlowsWeb.Endpoint, :url])
      assert url[:host] == "demo-bn4gb.sprites.app"
      assert url[:scheme] == "https"
      assert url[:port] == 443
      assert get_in(config, [:good_flows, :oauth, :issuer]) == "https://demo-bn4gb.sprites.app"
    after
      Enum.each(original, fn
        {key, nil} -> System.delete_env(key)
        {key, value} -> System.put_env(key, value)
      end)
    end
  end

  # Reads the config with the variables `env`, unsetting those that are nil.
  defp read_runtime(env, config_env \\ :dev) do
    original = Map.new(Map.keys(env), &{&1, System.get_env(&1)})

    try do
      System.put_env(env)
      {config, _imports} = Config.Reader.read_imports!("config/runtime.exs", env: config_env)
      config
    after
      System.put_env(original)
    end
  end

  describe "the database connections of a production node" do
    defp boot(env) do
      %{
        "DATABASE_URL" => "ecto://user@localhost/none",
        "SECRET_KEY_BASE" => String.duplicate("s", 64),
        "CLOAK_KEY" => Base.encode64(String.duplicate("k", 32)),
        "POSTMARK_API_KEY" => "key",
        "MAILER_FROM_EMAIL" => "from@example.com",
        "POOL_SIZE" => nil,
        "TEST_REPORT_MAX_CONCURRENT_UPLOADS" => nil
      }
      |> Map.merge(env)
      |> read_runtime(:prod)
      |> get_in([:good_flows, GoodFlows.Repo, :pool_size])
    end

    test "are enough by default and with one to spare" do
      assert boot(%{}) == 10
      assert boot(%{"POOL_SIZE" => "8"}) == 8
      assert boot(%{"POOL_SIZE" => "10", "TEST_REPORT_MAX_CONCURRENT_UPLOADS" => "4"}) == 10
    end

    test "may not all be held by uploads and reads" do
      for {pool, uploads} <- [{"7", "2"}, {"10", "5"}, {"10", "6"}, {"5", "1"}] do
        error =
          assert_raise RuntimeError, fn ->
            boot(%{"POOL_SIZE" => pool, "TEST_REPORT_MAX_CONCURRENT_UPLOADS" => uploads})
          end

        assert error.message =~ "POOL_SIZE (#{pool})"
        assert error.message =~ "#{uploads} test report uploads"
        assert error.message =~ "3 reads of a run's tests"
        assert error.message =~ "2 reads of CI health"
        assert error.message =~ "lower TEST_REPORT_MAX_CONCURRENT_UPLOADS"
      end
    end

    test "are at least twice the uploads" do
      assert_raise RuntimeError, ~r/at most half of/, fn ->
        boot(%{"POOL_SIZE" => "20", "TEST_REPORT_MAX_CONCURRENT_UPLOADS" => "11"})
      end
    end

    test "are counted by the pool_size in DATABASE_URL, which Ecto prefers to POOL_SIZE" do
      url = "ecto://user:hunter2@localhost/none?ssl=true&pool_size="

      assert boot(%{"DATABASE_URL" => url <> "8"}) == 8
      assert boot(%{"DATABASE_URL" => url <> "8", "POOL_SIZE" => "7"}) == 8
      assert boot(%{"DATABASE_URL" => url <> "7&pool_size=8"}) == 8

      assert boot(%{"DATABASE_URL" => url <> "22", "TEST_REPORT_MAX_CONCURRENT_UPLOADS" => "11"}) ==
               22

      for pool <- [nil, "20"] do
        error =
          assert_raise RuntimeError, fn ->
            boot(%{"DATABASE_URL" => url <> "7", "POOL_SIZE" => pool})
          end

        assert error.message =~ "pool_size in DATABASE_URL (7) must be more than 7"
        assert error.message =~ "Raise pool_size in DATABASE_URL, or lower"
        refute error.message =~ "POOL_SIZE"
        refute error.message =~ "hunter2"
      end

      error =
        assert_raise RuntimeError, ~r/at most half of/, fn ->
          boot(%{"DATABASE_URL" => url <> "21", "TEST_REPORT_MAX_CONCURRENT_UPLOADS" => "11"})
        end

      assert error.message =~ "pool_size in DATABASE_URL (21)"
      refute error.message =~ "hunter2"
    end

    # Ecto's own error for such a URL holds the password, so it is left to the
    # Repo to raise when it starts.
    test "are counted by POOL_SIZE when DATABASE_URL cannot be parsed" do
      for rest <- [
            "/none?pool_size=many",
            "/none?pool_size=",
            "/none?timeout=x&pool_size=20",
            "?pool_size=20"
          ] do
        url = "ecto://user:hunter2@localhost" <> rest
        assert boot(%{"DATABASE_URL" => url}) == 10

        error =
          assert_raise RuntimeError, fn -> boot(%{"DATABASE_URL" => url, "POOL_SIZE" => "7"}) end

        assert error.message =~ "POOL_SIZE (7)"
        refute error.message =~ "hunter2"
      end
    end
  end

  describe "storage and download limits" do
    test "both public download limits must be positive integers at boot" do
      max = "PUBLIC_DOWNLOAD_RATE_LIMIT_MAX"
      window = "PUBLIC_DOWNLOAD_RATE_LIMIT_WINDOW_SECONDS"
      config = read_runtime(%{max => "7", window => "90"})

      assert get_in(config, [:good_flows, GoodFlowsWeb.PublicDownloadLimiter]) == [
               max: 7,
               window_seconds: 90
             ]

      for key <- [max, window], value <- ["-1", "0", "2.5", ""] do
        assert_raise RuntimeError, ~r/#{key}/, fn -> read_runtime(%{key => value}) end
      end
    end

    test "defaults and the CACHE_S3_* settings are read" do
      config =
        read_runtime(%{
          "CACHE_S3_BUCKET" => "caches",
          "CACHE_S3_ENDPOINT" => "https://acct.r2.cloudflarestorage.com",
          "CACHE_S3_REGION" => "auto",
          "CACHE_S3_ACCESS_KEY_ID" => "id",
          "CACHE_S3_SECRET_ACCESS_KEY" => "secret"
        })

      store = get_in(config, [:good_flows, GoodFlows.Caches.ObjectStore])
      assert store[:bucket] == "caches"
      assert store[:endpoint] == "https://acct.r2.cloudflarestorage.com"
      assert get_in(config, [:good_flows, :cache_max_entry_bytes]) == 5_000_000_000
      assert get_in(config, [:good_flows, :cache_project_quota_bytes]) == 53_687_091_200
      assert get_in(config, [:good_flows, :cache_reservation_ttl_seconds]) == 7_200
      assert get_in(config, [:good_flows, :cache_max_keys_per_project]) == 1_000
    end

    test "CACHE_MAX_KEYS_PER_PROJECT is read" do
      config = read_runtime(%{"CACHE_MAX_KEYS_PER_PROJECT" => "25"})
      assert get_in(config, [:good_flows, :cache_max_keys_per_project]) == 25
    end

    test "the server refuses to boot with a bucket but blank credentials" do
      for {id, secret} <- [{"", "secret"}, {"id", ""}, {"", ""}] do
        assert_raise RuntimeError, ~r/CACHE_S3_ACCESS_KEY_ID/, fn ->
          read_runtime(%{
            "CACHE_S3_BUCKET" => "caches",
            "CACHE_S3_ACCESS_KEY_ID" => id,
            "CACHE_S3_SECRET_ACCESS_KEY" => secret
          })
        end
      end
    end

    test "the server refuses to boot with an upload URL TTL above the reservation TTL" do
      assert_raise RuntimeError, ~r/CACHE_UPLOAD_URL_TTL_SECONDS/, fn ->
        read_runtime(%{
          "CACHE_UPLOAD_URL_TTL_SECONDS" => "7201",
          "CACHE_RESERVATION_TTL_SECONDS" => "7200"
        })
      end

      config =
        read_runtime(%{
          "CACHE_UPLOAD_URL_TTL_SECONDS" => "7200",
          "CACHE_RESERVATION_TTL_SECONDS" => "7200"
        })

      assert get_in(config, [:good_flows, :cache_upload_url_ttl_seconds]) == 7_200
    end

    test "the server refuses to boot with a reservation TTL above a week" do
      assert_raise RuntimeError, ~r/CACHE_RESERVATION_TTL_SECONDS \(604801\)/, fn ->
        read_runtime(%{"CACHE_RESERVATION_TTL_SECONDS" => "604801"})
      end

      config = read_runtime(%{"CACHE_RESERVATION_TTL_SECONDS" => "604800"})
      assert get_in(config, [:good_flows, :cache_reservation_ttl_seconds]) == 604_800
    end

    test "an entry cap at R2's single-request limit is accepted" do
      config = read_runtime(%{"CACHE_MAX_ENTRY_BYTES" => "5363466240"})
      assert get_in(config, [:good_flows, :cache_max_entry_bytes]) == 5_363_466_240
    end

    test "the server refuses to boot with an entry cap above R2's limit" do
      assert_raise RuntimeError, ~r/CACHE_MAX_ENTRY_BYTES/, fn ->
        read_runtime(%{"CACHE_MAX_ENTRY_BYTES" => "5363466241"})
      end
    end

    test "the server refuses to boot with an entry cap above the project quota" do
      assert_raise RuntimeError, ~r/CACHE_PROJECT_QUOTA_BYTES/, fn ->
        read_runtime(%{
          "CACHE_MAX_ENTRY_BYTES" => "2000",
          "CACHE_PROJECT_QUOTA_BYTES" => "1000"
        })
      end
    end
  end
end
