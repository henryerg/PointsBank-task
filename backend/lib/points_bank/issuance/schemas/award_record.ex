defmodule PointsBank.Issuance.Schemas.AwardRecord do
  @moduledoc false

  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: false}
  schema "awards" do
    field :buyer_id, :binary_id
    field :member_id, :binary_id
    field :journal_id, :binary_id
    field :price_id, :binary_id
    field :eur_per_point, :decimal
    field :awarded_at, :utc_datetime_usec
  end
end
