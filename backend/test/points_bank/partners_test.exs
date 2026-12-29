defmodule PointsBank.PartnersTest do
  use PointsBank.DataCase, async: true
  use ExUnitProperties

  alias PointsBank.{Ledger, Partners}

  @january ~U[2026-01-01 00:00:00Z]
  @march ~U[2026-03-01 00:00:00Z]

  describe "register_buyer/1" do
    test "opens an empty prepaid account" do
      assert {:ok, buyer} = Partners.register_buyer("  Alpine Hotels ")
      assert buyer.name == "Alpine Hotels"
      assert Ledger.prepaid_balance(buyer.id) == {:ok, 0}
    end

    test "requires a name" do
      for invalid <- ["", "   ", String.duplicate("a", 201), nil] do
        assert Partners.register_buyer(invalid) == {:error, :invalid_name}
      end
    end
  end

  describe "price_in_force/2" do
    test "is the latest price effective at or before the moment" do
      buyer = buyer_fixture()
      schedule!(buyer, "0.01", @january)
      schedule!(buyer, "0.02", @march)

      assert rate_at(buyer, @january) == "0.01000000"
      assert rate_at(buyer, DateTime.add(@march, -1, :microsecond)) == "0.01000000"
      assert rate_at(buyer, @march) == "0.02000000"
      assert rate_at(buyer, ~U[2027-01-01 00:00:00Z]) == "0.02000000"
    end

    test "is missing before the first price" do
      buyer = buyer_fixture()
      schedule!(buyer, "0.01", @january)

      assert Partners.price_in_force(buyer.id, DateTime.add(@january, -1, :microsecond)) ==
               {:error, :no_price_in_force}
    end

    test "is separate for each buyer" do
      [first, second, unpriced] = for name <- ~w(First Second Third), do: buyer_fixture(name)
      schedule!(first, "0.01", @january)
      schedule!(second, "0.02", @january)

      assert rate_at(first, @march) == "0.01000000"
      assert rate_at(second, @march) == "0.02000000"
      assert Partners.price_in_force(unpriced.id, @march) == {:error, :no_price_in_force}
    end

    property "does not depend on the order in which prices were added" do
      check all days <- uniq_list_of(integer(0..60), min_length: 1, max_length: 6),
                asked_on <- integer(0..60),
                max_runs: 25 do
        buyer = buyer_fixture()

        for day <- days do
          schedule!(buyer, "0.#{100 + day}", DateTime.add(@january, day, :day))
        end

        expected = days |> Enum.filter(&(&1 <= asked_on)) |> Enum.max(fn -> nil end)

        case Partners.price_in_force(buyer.id, DateTime.add(@january, asked_on, :day)) do
          {:ok, price} -> assert Decimal.equal?(price.eur_per_point, "0.#{100 + expected}")
          {:error, :no_price_in_force} -> assert expected == nil
        end
      end
    end
  end

  describe "schedule_price/4" do
    test "rejects a second price for the same moment, even an equal one" do
      buyer = buyer_fixture()
      schedule!(buyer, "0.01", @january)

      for rate <- ["0.01", "0.02"] do
        assert Partners.schedule_price(buyer.id, Decimal.new(rate), @january, @january) ==
                 {:error, :price_already_scheduled}
      end

      assert rate_at(buyer, @january) == "0.01000000"
    end

    test "rejects a retroactive price" do
      yesterday = DateTime.add(DateTime.utc_now(), -1, :day)

      assert Partners.schedule_price(buyer_fixture().id, Decimal.new("0.01"), yesterday) ==
               {:error, :effective_in_past}
    end

    test "rejects an unknown buyer" do
      assert Partners.schedule_price(Ecto.UUID.generate(), Decimal.new("0.01"), @march, @march) ==
               {:error, :buyer_not_found}
    end
  end

  test "the database rejects changing or deleting a price" do
    buyer = buyer_fixture()
    schedule!(buyer, "0.01", @january)

    for statement <- ["UPDATE buyer_prices SET eur_per_point = 1", "DELETE FROM buyer_prices"] do
      assert {:error, %Postgrex.Error{postgres: %{code: :restrict_violation}}} =
               Repo.query(statement)
    end
  end

  defp schedule!(buyer, rate, effective_from) do
    {:ok, price} =
      Partners.schedule_price(buyer.id, Decimal.new(rate), effective_from, effective_from)

    price
  end

  defp rate_at(buyer, at) do
    {:ok, price} = Partners.price_in_force(buyer.id, at)
    Decimal.to_string(price.eur_per_point, :normal)
  end
end
