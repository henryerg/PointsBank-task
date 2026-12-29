# Demonstration data: two buyers whose prices change, four members, and the last quarter of
# 2026. See "Demonstration data" in README.md.
#
# Everything is created by the same functions that the API uses, so every rule and database
# constraint applies. Only the clock is simulated: the ledger dates a journal with
# `clock_timestamp()` of the database, which is replaced here until the transaction ends.
#
# It is one transaction, so the data exists completely or not at all. It does nothing when
# there are buyers already.

alias PointsBank.{Issuance, Ledger, Membership, Partners, Repo}

simulate_clock = fn ->
  Repo.query!("CREATE SCHEMA simulated_clock")

  Repo.query!("""
  CREATE FUNCTION simulated_clock.clock_timestamp() RETURNS timestamptz LANGUAGE sql
  AS $$ SELECT current_setting('simulated_clock.now')::timestamptz $$
  """)

  # Without naming pg_catalog last, PostgreSQL would search it first.
  Repo.query!("SET LOCAL search_path = simulated_clock, public, pg_catalog")
end

restore_clock = fn ->
  Repo.query!("SET LOCAL search_path TO DEFAULT")
  Repo.query!("DROP SCHEMA simulated_clock CASCADE")
end

set_time = fn time ->
  Repo.query!("SELECT set_config('simulated_clock.now', $1, true)", [time])
end

register_buyer = fn name, email, eur_per_point ->
  {:ok, buyer} = Partners.register_buyer(name, email)
  {:ok, _price} = Partners.schedule_price(buyer.id, Decimal.new(eur_per_point), :immediately)
  buyer
end

change_price = fn buyer, eur_per_point, effective_from ->
  {:ok, _price} = Partners.schedule_price(buyer.id, Decimal.new(eur_per_point), effective_from)
end

top_up = fn time, buyer, amount_cents ->
  set_time.(time)
  {:ok, _top_up} = Ledger.top_up(buyer.id, amount_cents, "seed-#{time}")
end

award = fn time, buyer, membership_number, points ->
  set_time.(time)

  {:ok, award} =
    Issuance.award_points(buyer.id, %{
      membership_number: membership_number,
      points: points,
      idempotency_key: "seed-#{time}"
    })

  award
end

reverse = fn time, award, points ->
  set_time.(time)
  params = %{points: points, idempotency_key: "seed-#{time}"}
  {:ok, _reversal} = Issuance.reverse_award(award.buyer_id, award.id, params)
end

create_demonstration_data = fn ->
  set_time.("2026-09-30T08:00:00Z")
  alpine = register_buyer.("Alpine Hotels", "accounts@alpine-hotels.example", "0.0085")
  city = register_buyer.("City Retail", "accounts@city-retail.example", "0.012345")

  # Agreed in advance: Alpine pays more from the middle of October, and less for a campaign
  # in November. City gets a lower price in November.
  change_price.(alpine, "0.0095", ~U[2026-10-15 00:00:00Z])
  change_price.(alpine, "0.006", ~U[2026-11-01 00:00:00Z])
  change_price.(alpine, "0.0095", ~U[2026-12-01 00:00:00Z])
  change_price.(city, "0.01", ~U[2026-11-10 00:00:00Z])

  for number <- 1..4, do: {:ok, _} = Membership.enroll_member("MEMBER000#{number}")

  # October: Alpine awards the same number of points at two prices.
  top_up.("2026-10-01T09:00:00Z", alpine, 100_000)
  top_up.("2026-10-01T10:00:00Z", city, 50_000)
  early = award.("2026-10-05T14:30:00Z", alpine, "MEMBER0001", 1_001)
  award.("2026-10-12T11:15:00Z", city, "MEMBER0001", 1_001)
  late = award.("2026-10-20T16:45:00Z", alpine, "MEMBER0002", 1_001)
  reverse.("2026-10-22T09:20:00Z", early, 333)

  # November: one October award is reversed further, at its original price.
  award.("2026-11-03T10:00:00Z", alpine, "MEMBER0003", 1_001)
  city_award = award.("2026-11-05T13:00:00Z", city, "MEMBER0004", 2_500)
  reverse.("2026-11-09T15:30:00Z", late, 1_001)
  reverse.("2026-11-12T08:45:00Z", early, 333)
  award.("2026-11-16T12:00:00Z", city, "MEMBER0002", 2_500)
  top_up.("2026-11-20T09:00:00Z", alpine, 25_000)
  reverse.("2026-11-24T17:10:00Z", city_award, 1_250)

  # December
  award.("2026-12-02T09:30:00Z", alpine, "MEMBER0004", 1_001)
  award.("2026-12-03T10:30:00Z", city, "MEMBER0003", 777)
end

if Partners.list_buyers() == [] do
  {:ok, :created} =
    Repo.transact(fn ->
      simulate_clock.()
      create_demonstration_data.()
      restore_clock.()
      {:ok, :created}
    end)

  IO.puts("Demonstration data created")
else
  IO.puts("There are buyers already, so no demonstration data was created")
end

for buyer <- Partners.list_buyers(), do: IO.puts("Buyer #{buyer.id} #{buyer.name}")
