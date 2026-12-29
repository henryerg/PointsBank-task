defmodule PointsBank.Membership.MemberRecord do
  @moduledoc false

  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}
  schema "members" do
    field :membership_number, :string

    timestamps(type: :utc_datetime_usec, updated_at: false)
  end
end
