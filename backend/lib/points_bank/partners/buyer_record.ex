defmodule PointsBank.Partners.BuyerRecord do
  @moduledoc false

  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: false}
  schema "buyers" do
    field :name, :string
    field :email, :string

    timestamps(type: :utc_datetime_usec, updated_at: false)
  end
end
