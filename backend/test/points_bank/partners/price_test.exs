defmodule PointsBank.Partners.PriceTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias PointsBank.Ledger.{MonetaryAmount, PointsQuantity}
  alias PointsBank.Partners.Price

  @now ~U[2026-06-01 12:00:00.000000Z]
  @max 9_007_199_254_740_991

  describe "cost/2" do
    test "is exact when no rounding is needed" do
      assert cost("0.0085", 200) == {:ok, %MonetaryAmount{cents: 170}}
    end

    test "rounds half a cent to the even cent" do
      # 0.5, 1.5, 2.5 and 3.5 cents
      assert for(points <- [1, 3, 5, 7], do: cents("0.005", points)) == [0, 2, 2, 4]
    end

    test "rounds to the nearest cent otherwise" do
      # 1.4999, 1.5001 and 2.5001 cents
      assert cents("0.014999", 1) == 1
      assert cents("0.015001", 1) == 2
      assert cents("0.025001", 1) == 3
    end

    test "rounds the total, not the cost of each point" do
      # Each point costs 0.4 cents, which would round to zero.
      assert cents("0.004", 1000) == 400
    end

    test "is zero for awards of half a cent or less" do
      assert cost("0.00000001", 1) == {:ok, %MonetaryAmount{cents: 0}}
      assert cost("0.005", 1) == {:ok, %MonetaryAmount{cents: 0}}
    end

    test "is rejected when it exceeds the safe range" do
      assert cost("0.01", @max) == {:ok, %MonetaryAmount{cents: @max}}
      assert cost("0.02", @max) == {:error, :cost_out_of_range}
      assert cost("9999.99999999", @max) == {:error, :cost_out_of_range}
    end

    property "matches half-even rounding done with integers only" do
      # Multiples of half a cent make exact ties, which random rates almost never hit.
      half_cents = map(integer(1..2_000), &(&1 * 500_000))

      check all rate_e8 <- one_of([half_cents, integer(1..999_999_999_999)]),
                points <- one_of([integer(1..100_000), integer(1..@max)]),
                max_runs: 1_000 do
        rate = Decimal.new(1, rate_e8, -8)
        # rate_e8 is in units of 10^-8 EUR, which is 10^-6 cents.
        expected = divide_half_even(rate_e8 * points, 1_000_000)

        if expected <= @max do
          assert {:ok, %MonetaryAmount{cents: ^expected}} = cost(rate, points)
        else
          assert cost(rate, points) == {:error, :cost_out_of_range}
        end
      end
    end
  end

  describe "validate_new/2" do
    test "accepts a price that applies now or later" do
      assert Price.validate_new(price("0.01", @now), @now) == :ok
      assert Price.validate_new(price("0.01", DateTime.add(@now, 1, :day)), @now) == :ok
    end

    test "rejects a price that would apply to the past" do
      assert Price.validate_new(price("0.01", DateTime.add(@now, -1, :microsecond)), @now) ==
               {:error, :effective_in_past}
    end

    test "accepts at most eight decimal places, ignoring trailing zeros" do
      assert Price.validate_new(price("0.00000001", @now), @now) == :ok
      assert Price.validate_new(price("0.0100000000", @now), @now) == :ok
      assert Price.validate_new(price("0.000000001", @now), @now) == {:error, :invalid_price}
    end

    test "rejects prices that are not positive, too large or not a Decimal" do
      for invalid <- ["0", "-0.01", "10000", "NaN", "Infinity"] do
        assert Price.validate_new(price(invalid, @now), @now) == {:error, :invalid_price}
      end

      for invalid <- [0.01, 1, nil] do
        assert Price.validate_new(%{price("1", @now) | eur_per_point: invalid}, @now) ==
                 {:error, :invalid_price}
      end
    end
  end

  defp cents(rate, points) do
    {:ok, %MonetaryAmount{cents: cents}} = cost(rate, points)
    cents
  end

  defp cost(rate, points), do: Price.cost(price(rate, @now), %PointsQuantity{points: points})

  defp price(rate, effective_from) do
    %Price{
      id: "price",
      buyer_id: "buyer",
      eur_per_point: Decimal.new(rate),
      effective_from: effective_from
    }
  end

  defp divide_half_even(numerator, denominator) do
    quotient = div(numerator, denominator)
    twice_remainder = 2 * rem(numerator, denominator)

    cond do
      twice_remainder > denominator -> quotient + 1
      twice_remainder == denominator -> quotient + rem(quotient, 2)
      true -> quotient
    end
  end
end
