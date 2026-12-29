defmodule PointsBank.Issuance.ReversalCommand do
  @moduledoc """
  A buyer's validated request to reverse some or all points of an award.

  It names only the award. The member and the price are those of the award.
  """

  alias PointsBank.Idempotency.Request
  alias PointsBank.Ledger.PointsQuantity

  @enforce_keys [:award_id, :points, :request]
  defstruct [:award_id, :points, :request]

  @type t :: %__MODULE__{
          award_id: Ecto.UUID.t(),
          points: PointsQuantity.t(),
          request: Request.t()
        }
  @type error :: :invalid_points | :idempotency_key_required | :invalid_idempotency_key

  @spec new(Ecto.UUID.t(), Ecto.UUID.t(), map()) :: {:ok, t()} | {:error, error()}
  def new(buyer_id, award_id, params) do
    with {:ok, points} <- PointsQuantity.new(params[:points]),
         fields = [award_id: award_id, points: points.points],
         {:ok, request} <- Request.new(buyer_id, :reversal, params[:idempotency_key], fields) do
      {:ok, %__MODULE__{award_id: award_id, points: points, request: request}}
    end
  end
end
