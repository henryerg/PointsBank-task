defmodule PointsBank.Issuance.AwardCommand do
  @moduledoc """
  A buyer's validated request to award points to a member.
  """

  alias PointsBank.Idempotency.Request
  alias PointsBank.Ledger.PointsQuantity
  alias PointsBank.Membership.MembershipNumber

  @enforce_keys [:membership_number, :points, :request]
  defstruct [:membership_number, :points, :request]

  @type t :: %__MODULE__{
          membership_number: String.t(),
          points: PointsQuantity.t(),
          request: Request.t()
        }
  @type error ::
          :invalid_membership_number
          | :invalid_points
          | :idempotency_key_required
          | :invalid_idempotency_key

  @spec new(Ecto.UUID.t(), map()) :: {:ok, t()} | {:error, error()}
  def new(buyer_id, params) do
    with {:ok, membership_number} <- MembershipNumber.parse(params[:membership_number]),
         {:ok, points} <- PointsQuantity.new(params[:points]),
         fields = [membership_number: membership_number, points: points.points],
         {:ok, request} <- Request.new(buyer_id, :award, params[:idempotency_key], fields) do
      {:ok, %__MODULE__{membership_number: membership_number, points: points, request: request}}
    end
  end
end
