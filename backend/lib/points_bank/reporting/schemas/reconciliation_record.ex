defmodule PointsBank.Reporting.Schemas.ReconciliationRecord do
  @moduledoc false

  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}
  schema "reconciliations" do
    field :checked_at, :utc_datetime_usec
    field :journal_count, :integer
    field :account_count, :integer
    field :discrepancy_count, :integer

    embeds_many :discrepancies, Discrepancy, primary_key: false do
      field :rule, :string
      field :journal_id, :binary_id
      field :account_id, :binary_id
      field :account_type, :string
      field :owner_id, :binary_id
      field :unit, :string
      field :expected, :integer
      field :actual, :integer
    end
  end
end
