defmodule PointsBank.Repo do
  # A boundary of its own, so contexts can depend on it while the web layer cannot.
  use Boundary, top_level?: true

  use Ecto.Repo,
    otp_app: :points_bank,
    adapter: Ecto.Adapters.Postgres
end
