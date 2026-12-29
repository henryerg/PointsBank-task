import Config

config :points_bank,
  ecto_repos: [PointsBank.Repo],
  generators: [timestamp_type: :utc_datetime_usec, binary_id: true]

config :points_bank, PointsBank.Repo,
  migration_primary_key: [type: :binary_id],
  migration_timestamps: [type: :utc_datetime_usec]

config :points_bank, PointsBankWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [json: PointsBankWeb.ErrorJSON],
    layout: false
  ]

config :points_bank, Oban,
  repo: PointsBank.Repo,
  queues: [notifications: 5, reconciliation: 1],
  # In UTC, when little else happens.
  cron: [crontab: [{"0 2 * * *", PointsBank.Reporting.Workers.ReconciliationWorker}]],
  # Finished jobs stay long enough to look into a failure.
  pruner: [max_age: {7, :days}],
  # Jobs of a node that stopped. Longer than any job is allowed to run.
  lifeline: [rescue_after: {1, :hour}]

config :points_bank, PointsBank.Reporting.Notifier, PointsBank.Reporting.EmailNotifier

config :points_bank, PointsBank.Reporting.EmailNotifier, timeout_ms: 30_000

config :points_bank, PointsBank.Reporting.Mailer,
  adapter: Swoosh.Adapters.SMTP,
  # Oban repeats failed deliveries, so the client must not.
  retries: 0,
  # The relay is addressed directly.
  no_mx_lookups: true

# Only needed for adapters that send mail over HTTP.
config :swoosh, api_client: false

config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

config :phoenix, :json_library, Jason

# Must remain last so environment-specific values override the ones above.
import_config "#{config_env()}.exs"
