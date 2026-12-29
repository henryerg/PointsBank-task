defmodule PointsBank.Reporting.StatementReady do
  @moduledoc """
  The message that tells a buyer a statement has been finalized.

  Its ID comes from the statement, so every attempt to deliver it has the same one.
  """

  alias PointsBank.Partners.Buyer
  alias PointsBank.Reporting.{Statement, StatementPeriod}

  @enforce_keys [:id, :statement_id, :buyer_name, :email, :period]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          id: String.t(),
          statement_id: Ecto.UUID.t(),
          buyer_name: String.t(),
          email: String.t(),
          period: StatementPeriod.t()
        }

  @spec new(Statement.t(), Buyer.t()) :: {:ok, t()} | {:error, :no_email_address}
  def new(%Statement{}, %Buyer{email: nil}), do: {:error, :no_email_address}

  def new(%Statement{status: :finalized} = statement, %Buyer{} = buyer) do
    {:ok,
     %__MODULE__{
       id: "statement-ready.#{statement.id}",
       statement_id: statement.id,
       buyer_name: buyer.name,
       email: buyer.email,
       period: statement.period
     }}
  end
end
