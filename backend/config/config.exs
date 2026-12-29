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

# Queues are declared together with the workers that use them.
config :points_bank, Oban,
  repo: PointsBank.Repo,
  queues: []

config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

config :phoenix, :json_library, Jason

# Must remain last so environment-specific values override the ones above.
import_config "#{config_env()}.exs"
