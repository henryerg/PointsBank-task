defmodule PointsBank.Idempotency do
  @moduledoc """
  Makes a financial operation happen once, however often its request is sent.

  The operation claims its key inside its own transaction. The claim and the record it
  creates therefore commit together or not at all, so a key that exists always belongs
  to an operation that succeeded.

      Repo.transact(fn ->
        case Idempotency.claim(request) do
          {:new, id} -> create the record with this ID
          {:replay, id} -> return the existing record with this ID
          {:error, reason} -> {:error, reason}
        end
      end)
  """

  use Boundary, deps: [PointsBank.Repo], exports: [Request]

  alias PointsBank.Idempotency.{KeyRecord, Request}
  alias PointsBank.Repo

  @doc """
  Claims the key of a request, or finds the record that an identical request created.

  If another transaction is using the same key, this waits until it ends.
  """
  @spec claim(Request.t()) ::
          {:new, Ecto.UUID.t()} | {:replay, Ecto.UUID.t()} | {:error, :idempotency_conflict}
  def claim(%Request{} = request) do
    if not Repo.in_transaction?() do
      raise "PointsBank.Idempotency.claim/1 must be called inside a transaction"
    end

    scope = [buyer_id: request.buyer_id, operation: request.operation, key: request.key]
    fingerprint = Request.fingerprint(request)
    resource_id = Ecto.UUID.generate()
    row = Map.new(scope ++ [fingerprint: fingerprint, resource_id: resource_id])

    case Repo.insert_all(KeyRecord, [row], on_conflict: :nothing) do
      {1, _} ->
        {:new, resource_id}

      {0, _} ->
        case Repo.get_by!(KeyRecord, scope) do
          %{fingerprint: ^fingerprint, resource_id: resource_id} -> {:replay, resource_id}
          _other -> {:error, :idempotency_conflict}
        end
    end
  end
end
