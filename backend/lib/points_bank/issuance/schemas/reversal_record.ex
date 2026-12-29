defmodule PointsBank.Issuance.Schemas.ReversalRecord do
  @moduledoc false

  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: false}
  schema "reversals" do
    field :award_id, :binary_id
    field :journal_id, :binary_id
    field :reversed_at, :utc_datetime_usec
  end
end
