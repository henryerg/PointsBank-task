defmodule PointsBank.Partners do
  @moduledoc """
  Buyers and the prices agreed with each of them.
  """

  use Boundary, deps: [PointsBank.Ledger, PointsBank.Repo], exports: [Buyer, Price]

  import Ecto.Query

  alias PointsBank.Ledger
  alias PointsBank.Partners.{Buyer, BuyerRecord, Price, PriceRecord}
  alias PointsBank.Repo

  @doc "Registers a buyer and opens its prepaid account."
  @spec register_buyer(term()) :: {:ok, Buyer.t()} | {:error, :invalid_name}
  def register_buyer(name) do
    with {:ok, buyer} <- Buyer.new(Ecto.UUID.generate(), name) do
      Repo.transact(fn ->
        Repo.insert!(%BuyerRecord{id: buyer.id, name: buyer.name})
        :ok = Ledger.open_buyer_account(buyer.id)
        {:ok, buyer}
      end)
    end
  end

  @doc """
  Adds a price that applies from `effective_from` until the buyer's next price.

  A price for a moment in the past is rejected, because awards may already have used
  the earlier one. So is a second price for the same moment.
  """
  @spec schedule_price(Ecto.UUID.t(), Decimal.t(), DateTime.t() | :immediately) ::
          {:ok, Price.t()}
          | {:error,
             :invalid_price | :effective_in_past | :price_already_scheduled | :buyer_not_found}
  def schedule_price(buyer_id, eur_per_point, effective_from) do
    Repo.transact(fn ->
      with {:ok, account} <- Ledger.fetch_buyer_account(buyer_id) do
        # Awards take the same lock. Those before it are dated before `now`, and those
        # after it see this price, so none can use the wrong one.
        %{locked_at: now} = Ledger.lock_accounts([account])

        price = %Price{
          id: Ecto.UUID.generate(),
          buyer_id: account.owner_id,
          eur_per_point: eur_per_point,
          effective_from: effective_time(effective_from, now)
        }

        with :ok <- Price.validate_new(price, now), do: insert_price(price)
      end
    end)
  end

  @doc """
  The buyer's price at a given moment: the latest one effective at or before it.

  There is no default. A buyer without a price cannot award points.
  """
  @spec price_in_force(Ecto.UUID.t(), DateTime.t()) ::
          {:ok, Price.t()} | {:error, :no_price_in_force}
  def price_in_force(buyer_id, at) do
    query =
      from price in PriceRecord,
        where: price.buyer_id == ^buyer_id and price.effective_from <= ^to_utc_microseconds(at),
        order_by: [desc: price.effective_from],
        limit: 1

    case Repo.one(query) do
      nil -> {:error, :no_price_in_force}
      record -> {:ok, to_price(record)}
    end
  end

  defp insert_price(price) do
    changeset =
      PriceRecord
      |> struct!(Map.from_struct(price))
      |> Ecto.Changeset.change()
      |> Ecto.Changeset.unique_constraint(:effective_from,
        name: :buyer_prices_buyer_id_effective_from_index
      )

    case Repo.insert(changeset) do
      {:ok, _record} -> {:ok, price}
      {:error, _changeset} -> {:error, :price_already_scheduled}
    end
  end

  defp effective_time(:immediately, now), do: now
  defp effective_time(%DateTime{} = effective_from, _now), do: to_utc_microseconds(effective_from)

  # The database column requires UTC with microseconds.
  defp to_utc_microseconds(datetime) do
    %{microsecond: {microsecond, _precision}} = utc = DateTime.shift_zone!(datetime, "Etc/UTC")
    %{utc | microsecond: {microsecond, 6}}
  end

  defp to_price(%PriceRecord{} = record) do
    %Price{
      id: record.id,
      buyer_id: record.buyer_id,
      eur_per_point: record.eur_per_point,
      effective_from: record.effective_from
    }
  end
end
