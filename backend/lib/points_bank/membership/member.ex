defmodule PointsBank.Membership.Member do
  @moduledoc """
  A person enrolled in the programme. The ledger holds their points balance.
  """

  @enforce_keys [:id, :membership_number]
  defstruct [:id, :membership_number]

  @type t :: %__MODULE__{id: Ecto.UUID.t(), membership_number: String.t()}
end
