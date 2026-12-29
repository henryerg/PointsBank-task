defmodule PointsBank.Ledger.Schemas.PostingRecord do
  @moduledoc false

  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}
  schema "ledger_postings" do
    field :journal_id, :binary_id
    field :account_id, :binary_id
    field :unit, Ecto.Enum, values: [:eur_cents, :points]
    field :direction, Ecto.Enum, values: [:debit, :credit]
    field :amount, :integer
  end
end
