import Config

# Evaluated at boot in every environment, including releases.

config :points_bank, PointsBank.Repo,
  hostname: System.get_env("POSTGRES_HOST", "localhost"),
  username: System.fetch_env!("POSTGRES_USER"),
  password: System.fetch_env!("POSTGRES_PASSWORD")

if System.get_env("PHX_SERVER") do
  config :points_bank, PointsBankWeb.Endpoint, server: true
end

if config_env() == :prod do
  config :points_bank, PointsBank.Repo,
    database: System.fetch_env!("POSTGRES_DB"),
    pool_size: String.to_integer(System.get_env("POOL_SIZE", "10"))

  config :points_bank, PointsBankWeb.Endpoint,
    url: [host: System.get_env("PHX_HOST", "localhost")],
    http: [ip: {0, 0, 0, 0}, port: 4000],
    secret_key_base: System.fetch_env!("SECRET_KEY_BASE")
end
