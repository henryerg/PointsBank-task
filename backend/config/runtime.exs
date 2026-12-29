import Config

# Evaluated at boot in every environment, including releases.

config :points_bank, PointsBank.Repo,
  hostname: System.get_env("POSTGRES_HOST", "localhost"),
  username: System.fetch_env!("POSTGRES_USER"),
  password: System.fetch_env!("POSTGRES_PASSWORD")

if config_env() != :test do
  relay = System.fetch_env!("SMTP_HOST")

  # Credentials are only ever sent over a verified TLS connection.
  authentication =
    case System.get_env("SMTP_USERNAME", "") do
      "" ->
        [auth: :never, tls: :never]

      username ->
        [
          auth: :always,
          username: username,
          password: System.fetch_env!("SMTP_PASSWORD"),
          tls: :always,
          tls_options: [
            verify: :verify_peer,
            cacerts: :public_key.cacerts_get(),
            server_name_indication: String.to_charlist(relay),
            depth: 5,
            customize_hostname_check: [
              match_fun: :public_key.pkix_verify_hostname_match_fun(:https)
            ]
          ]
        ]
    end

  config :points_bank,
         PointsBank.Reporting.Mailer,
         [relay: relay, port: String.to_integer(System.get_env("SMTP_PORT", "587"))] ++
           authentication

  config :points_bank, PointsBank.Reporting.EmailNotifier, from: System.fetch_env!("MAIL_FROM")
end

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
