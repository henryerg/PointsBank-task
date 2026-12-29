defmodule PointsBank.Ledger.Schemas.BalanceRecord do
  @moduledoc false

  use Ecto.Schema

  @primary_key {:account_id, :binary_id, autogenerate: false}
  schema "ledger_account_balances" do
    field :balance, :integer
  end
end
