defmodule PointsBank.Ledger.Schemas.JournalRecord do
  @moduledoc false

  use Ecto.Schema

  alias PointsBank.Ledger.Journal

  @primary_key {:id, :binary_id, autogenerate: false}
  schema "ledger_journals" do
    field :kind, Ecto.Enum, values: Journal.kinds()
    field :occurred_at, :utc_datetime_usec
    field :reverses_journal_id, :binary_id
  end
end
