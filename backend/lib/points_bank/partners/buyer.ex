defmodule PointsBank.Partners.Buyer do
  @moduledoc """
  A partner business that prepays EUR and awards points.
  """

  @max_name_length 200

  @enforce_keys [:id, :name]
  defstruct [:id, :name]

  @type t :: %__MODULE__{id: Ecto.UUID.t(), name: String.t()}

  @spec new(Ecto.UUID.t(), term()) :: {:ok, t()} | {:error, :invalid_name}
  def new(id, name) when is_binary(name) do
    name = String.trim(name)

    if String.length(name) in 1..@max_name_length do
      {:ok, %__MODULE__{id: id, name: name}}
    else
      {:error, :invalid_name}
    end
  end

  def new(_id, _name), do: {:error, :invalid_name}
end
