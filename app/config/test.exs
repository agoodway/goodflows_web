import Config

# Only in tests, remove the complexity from the password hashing algorithm
config :bcrypt_elixir, :log_rounds, 1

# Configure your database
#
# The MIX_TEST_PARTITION environment variable can be used
# to provide built-in test partitioning in CI environment.
# Run `mix help test` for more information.
config :good_flows, GoodFlows.Repo,
  username: "postgres",
  password: "postgres",
  hostname: "localhost",
  database: "good_flows_test#{System.get_env("MIX_TEST_PARTITION")}",
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: System.schedulers_online() * 2,
  # A checkout under a full CI run waits for a connection instead of being
  # dropped after DBConnection's 50 ms default; a deadlock fails within 10 s.
  queue_target: 5000,
  queue_interval: 10_000

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :good_flows, GoodFlowsWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "WOfQglvaxzm4BnsDuxAim8osKhtzkaIagyoNYnJxtNd9wVZq2jGcTRq3X41iKb0u",
  server: false

config :good_flows, :oauth,
  issuer: "http://localhost:4002",
  provision_local_client: true,
  dcr_ip_limit: 1_000,
  dcr_global_limit: 10_000

config :boruta, Boruta.Oauth, issuer: "http://localhost:4002"

# Fixed encryption key for tests only.
config :good_flows, GoodFlows.Vault, key: "OItCtf1i+OuEvu0P7Ik+csu7g7Rx1cO0Jz/7NNwFjwk="

# Short Spry deadlines so timeout tests run quickly.
config :good_flows, GoodFlows.Spry,
  step_timeout_ms: 300,
  run_timeout_ms: 1_500,
  output_limit_bytes: 65_536,
  # Unroutable so a test that misses a stub can never reach the real API.
  sprites_base_url: "http://127.0.0.1:9"

# Small test report body limit so size tests stay fast (fixtures are ~10 KB);
# high admission caps so concurrent async tests are never refused. Tests for
# the real limit and for cap exhaustion override these temporarily.
# (config/runtime.exs leaves test report settings alone in test.)
config :good_flows,
  test_report_max_body_bytes: 32_768,
  test_report_max_concurrent_uploads: 1_000,
  test_report_max_concurrent_uploads_per_account: 1_000,
  test_report_read_timeout_ms: 60_000,
  test_report_max_heap_bytes: 2_147_483_648,
  test_report_db_timeout_ms: 15_000,
  # Small enough that size tests stay fast; fixtures are well under it.
  workflow_run_max_body_bytes: 8_192,
  workflow_run_read_timeout_ms: 30_000,
  workflow_run_db_timeout_ms: 15_000

# The change editor validates a draft at once instead of after a 1 s pause.
config :good_flows, draft_validation_delay_ms: 0

# Remote caches use the in-memory object store (started in test_helper.exs).
# The limits keep the defaults from config/config.exs.
config :good_flows, GoodFlows.Caches.ObjectStore,
  adapter: GoodFlows.Caches.ObjectStore.Fake,
  bucket: "test-caches"

# Webhooks: loopback receivers, quick retries, and no dispatcher started by
# the application (tests start their own).
config :good_flows,
  webhooks_allow_loopback: true,
  webhook_backoff_base_ms: 100,
  webhook_dispatcher: false

# Lets tests collect Sentry events (none are sent: there is no DSN).
config :sentry, test_mode: true

# In test we don't send emails
config :good_flows, GoodFlows.Mailer, adapter: Swoosh.Adapters.Test

# Disable swoosh api client as it is only required for production adapters
config :swoosh, :api_client, false

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Enable helpful, but potentially expensive runtime checks
config :phoenix_live_view,
  enable_expensive_runtime_checks: true

# Sort query params output of verified routes for robust url comparisons
config :phoenix,
  sort_verified_routes_query_params: true

# Strict evidence counts runs only through a verified producer binding; the
# suite uses a stub (test/support/trusted_producer.ex).
config :good_flows, :workflow_run_producer, GoodFlows.TrustedProducer
