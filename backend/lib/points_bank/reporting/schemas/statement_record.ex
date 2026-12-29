defmodule PointsBank.Reporting.Schemas.StatementRecord do
  @moduledoc false

  use Ecto.Schema

  alias PointsBank.Reporting.StatementEntry

  @primary_key {:id, :binary_id, autogenerate: false}
  schema "statements" do
    field :buyer_id, :binary_id
    field :period_from, :date
    field :period_to, :date
    field :finalized_at, :utc_datetime_usec
    field :opening_balance_cents, :integer
    field :top_ups_cents, :integer
    field :awards_cents, :integer
    field :reversals_cents, :integer
    field :closing_balance_cents, :integer

    embeds_many :entries, Entry, primary_key: {:id, :binary_id, autogenerate: false} do
      field :type, Ecto.Enum, values: StatementEntry.types()
      field :occurred_at, :utc_datetime_usec
      field :amount_cents, :integer
      field :award_id, :binary_id
      field :membership_number, :string
      field :points, :integer
      field :eur_per_point, :decimal
    end
  end
end
