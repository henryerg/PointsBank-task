import Config

config :points_bank, PointsBank.Repo,
  database: "points_bank_dev",
  stacktrace: true,
  show_sensitive_data_on_connection_error: true

config :points_bank, PointsBankWeb.Endpoint,
  # Bind to all interfaces so the port can be published from the container.
  http: [ip: {0, 0, 0, 0}],
  check_origin: false,
  code_reloader: true,
  # Clients get the same JSON errors as in production. Stack traces are in the log.
  debug_errors: false,
  # Regenerated on every boot: nothing in this API outlives a restart.
  secret_key_base: Base.encode64(:crypto.strong_rand_bytes(48)),
  watchers: []

config :logger, :default_formatter, format: "[$level] $message\n"

config :phoenix, :stacktrace_depth, 20
config :phoenix, :plug_init_mode, :runtime
