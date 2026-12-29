defmodule PointsBank.Reporting.Schemas.NotificationRecord do
  @moduledoc false

  use Ecto.Schema

  @primary_key {:statement_id, :binary_id, autogenerate: false}
  schema "statement_notifications" do
    field :status, Ecto.Enum, values: [:pending, :delivered, :failed]
    field :last_error, :string
    field :delivered_at, :utc_datetime_usec

    timestamps(type: :utc_datetime_usec)
  end
end
