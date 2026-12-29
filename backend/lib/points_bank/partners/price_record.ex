defmodule PointsBank.Partners.PriceRecord do
  @moduledoc false

  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: false}
  schema "buyer_prices" do
    field :buyer_id, :binary_id
    field :eur_per_point, :decimal
    field :effective_from, :utc_datetime_usec

    timestamps(type: :utc_datetime_usec, updated_at: false)
  end
end
