# Development data: mix run priv/repo/seeds.exs
#
# Runs on every start of the development stack, so it does nothing when buyers exist.

alias PointsBank.{Membership, Partners, Repo}

if Repo.aggregate("buyers", :count) == 0 do
  now = DateTime.utc_now()

  for {name, eur_per_point} <- [{"Alpine Hotels", "0.0085"}, {"City Retail", "0.012345"}] do
    {:ok, buyer} = Partners.register_buyer(name)
    {:ok, _price} = Partners.schedule_price(buyer.id, Decimal.new(eur_per_point), now, now)
  end

  for membership_number <- ["MEMBER0001", "MEMBER0002"] do
    {:ok, _member} = Membership.enroll_member(membership_number)
  end
end

%{rows: buyers} = Repo.query!("SELECT id::text, name FROM buyers ORDER BY name")
for [id, name] <- buyers, do: IO.puts("Buyer #{id} #{name}")
