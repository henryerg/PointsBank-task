defmodule PointsBank.Idempotency.KeyRecord do
  @moduledoc false

  use Ecto.Schema

  @primary_key false
  schema "idempotency_keys" do
    field :buyer_id, :binary_id, primary_key: true
    field :operation, Ecto.Enum, values: [:top_up, :award, :reversal], primary_key: true
    field :key, :string, primary_key: true
    field :fingerprint, :binary
    field :resource_id, :binary_id
  end
end
