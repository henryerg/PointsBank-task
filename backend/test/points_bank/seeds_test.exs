defmodule PointsBank.SeedsTest do
  @moduledoc "The demonstration data that the README describes."

  use PointsBank.CommittedCase, async: false

  import ExUnit.CaptureIO

  alias PointsBank.{Ledger, Membership, Partners, Release, Reporting}

  test "creates consistent data once, with the statements shown in the README" do
    committed(fn ->
      assert seed() =~ "Demonstration data created"
      assert seed() =~ "no demonstration data was created"

      assert_ledger_is_consistent()

      assert [%{name: "Alpine Hotels"} = alpine, %{name: "City Retail"} = city] =
               Partners.list_buyers()

      assert totals(alpine, "2026-10-01", "2026-11-01") == {0, 100_000, 1_802, 283, 98_481}
      assert totals(alpine, "2026-11-01", "2026-12-01") == {98_481, 25_000, 601, 1_234, 124_114}
      assert totals(city, "2026-10-01", "2026-11-01") == {0, 50_000, 1_236, 0, 48_764}
      assert totals(city, "2026-11-01", "2026-12-01") == {48_764, 0, 5_586, 1_543, 44_721}
    end)
  end

  test "leaves the real clock in place" do
    committed(fn ->
      seed()
      [buyer | _] = Partners.list_buyers()
      {:ok, top_up} = Ledger.top_up(buyer.id, 1, unique_key())

      assert DateTime.diff(DateTime.utc_now(), top_up.occurred_at) in 0..60
    end)
  end

  test "creates nothing when a part of it fails" do
    committed(fn ->
      {:ok, _member} = Membership.enroll_member("MEMBER0003")

      assert_raise MatchError, fn -> seed() end

      assert Partners.list_buyers() == []
      assert {:error, :member_not_found} = Membership.resolve("MEMBER0001")

      assert %{rows: []} =
               Repo.query!("SELECT 1 FROM pg_namespace WHERE nspname = 'simulated_clock'")
    end)
  end

  defp seed, do: capture_io(fn -> Release.seed() end)

  defp totals(buyer, from, to) do
    {:ok, %{status: :closed, totals: totals}} = Reporting.read_statement(buyer.id, from, to)

    {totals.opening_balance_cents, totals.top_ups_cents, totals.awards_cents,
     totals.reversals_cents, totals.closing_balance_cents}
  end
end
