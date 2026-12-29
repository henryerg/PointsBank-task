defmodule PointsBank.Ledger.Schemas.BalanceRecord do
  @moduledoc false

  use Ecto.Schema

  @primary_key {:account_id, :binary_id, autogenerate: false}
  schema "ledger_account_balances" do
    field :balance, :integer
    field :closed_until, :utc_datetime_usec
  end
end
