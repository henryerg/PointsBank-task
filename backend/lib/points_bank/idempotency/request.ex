defmodule PointsBank.Idempotency.Request do
  @moduledoc """
  A validated request that must take effect only once.

  A key belongs to one buyer and one operation. The fingerprint identifies what was
  asked for, including the resources involved, so that a reused key can be told apart
  from a retry.
  """

  @key_format ~r/\A[\x21-\x7E]{1,255}\z/

  @enforce_keys [:buyer_id, :operation, :key, :fields]
  defstruct [:buyer_id, :operation, :key, :fields]

  @type operation :: :top_up | :award | :reversal
  @type fields :: [{atom(), String.t() | integer()}]
  @type t :: %__MODULE__{
          buyer_id: Ecto.UUID.t(),
          operation: operation(),
          key: String.t(),
          fields: fields()
        }

  @doc """
  Builds a request from a key supplied by the client and fields that are already in
  canonical form. The order of the fields is part of the fingerprint.
  """
  @spec new(Ecto.UUID.t(), operation(), term(), fields()) ::
          {:ok, t()} | {:error, :idempotency_key_required | :invalid_idempotency_key}
  def new(_buyer_id, _operation, nil, _fields), do: {:error, :idempotency_key_required}

  def new(buyer_id, operation, key, fields) do
    if is_binary(key) and key =~ @key_format do
      {:ok, %__MODULE__{buyer_id: buyer_id, operation: operation, key: key, fields: fields}}
    else
      {:error, :invalid_idempotency_key}
    end
  end

  @spec fingerprint(t()) :: binary()
  def fingerprint(%__MODULE__{} = request) do
    canonical =
      Jason.encode!([
        [:buyer_id, request.buyer_id],
        [:operation, request.operation]
        | Enum.map(request.fields, &Tuple.to_list/1)
      ])

    :crypto.hash(:sha256, canonical)
  end
end
