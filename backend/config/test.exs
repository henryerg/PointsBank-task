import Config

config :points_bank, PointsBank.Repo,
  # MIX_TEST_PARTITION lets several test runs use separate databases in parallel.
  database: "points_bank_test#{System.get_env("MIX_TEST_PARTITION")}",
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: System.schedulers_online() * 2

config :points_bank, PointsBankWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: Base.encode64(:crypto.strong_rand_bytes(48)),
  server: false

# Jobs run only when a test asks for them.
config :points_bank, Oban, testing: :manual

config :points_bank, PointsBank.Reporting.Notifier, PointsBank.Reporting.MockNotifier

# The adapter's own test starts a mail server on a free port.
config :points_bank, PointsBank.Reporting.EmailNotifier,
  from: "statements@points-bank.example",
  timeout_ms: 300

config :points_bank, PointsBank.Reporting.Mailer, relay: "127.0.0.1", tls: :never, auth: :never

config :logger, level: :warning

config :phoenix, :plug_init_mode, :runtime
config :phoenix, sort_verified_routes_query_params: true
