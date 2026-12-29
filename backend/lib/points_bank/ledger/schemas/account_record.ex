defmodule PointsBank.Ledger.Schemas.AccountRecord do
  @moduledoc false

  use Ecto.Schema

  alias PointsBank.Ledger.Account

  @primary_key {:id, :binary_id, autogenerate: false}
  schema "ledger_accounts" do
    field :type, Ecto.Enum, values: Account.types()
    field :unit, Ecto.Enum, values: [:eur_cents, :points]
    field :owner_id, :binary_id
  end
end
