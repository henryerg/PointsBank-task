defmodule PointsBank.Partners.Buyer do
  @moduledoc """
  A partner business that prepays EUR and awards points.

  `email` is where its notifications go. It is nil only for a buyer registered before
  addresses were recorded.
  """

  @max_name_length 200
  @max_email_length 254

  @enforce_keys [:id, :name, :email]
  defstruct [:id, :name, :email]

  @type t :: %__MODULE__{id: Ecto.UUID.t(), name: String.t(), email: String.t() | nil}

  @spec new(Ecto.UUID.t(), term(), term()) ::
          {:ok, t()} | {:error, :invalid_name | :invalid_email}
  def new(id, name, email) do
    with {:ok, name} <- parse_name(name),
         {:ok, email} <- parse_email(email) do
      {:ok, %__MODULE__{id: id, name: name, email: email}}
    end
  end

  defp parse_name(name) when is_binary(name) do
    name = String.trim(name)
    if String.length(name) in 1..@max_name_length, do: {:ok, name}, else: {:error, :invalid_name}
  end

  defp parse_name(_name), do: {:error, :invalid_name}

  # Only the shape is checked. Whether an address works is known once mail is sent to it.
  defp parse_email(email) when is_binary(email) and byte_size(email) <= @max_email_length do
    if email =~ ~r/\A[^\s@<>,;]+@[^\s@<>,;]+\z/, do: {:ok, email}, else: {:error, :invalid_email}
  end

  defp parse_email(_email), do: {:error, :invalid_email}
end
