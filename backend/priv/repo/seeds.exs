# Development data: mix run priv/repo/seeds.exs
#
# Runs on every start of the development stack, so it does nothing when buyers exist.

alias PointsBank.{Membership, Partners, Repo}

if Repo.aggregate("buyers", :count) == 0 do
  for {name, email, eur_per_point} <- [
        {"Alpine Hotels", "accounts@alpine-hotels.example", "0.0085"},
        {"City Retail", "accounts@city-retail.example", "0.012345"}
      ] do
    {:ok, buyer} = Partners.register_buyer(name, email)
    {:ok, _price} = Partners.schedule_price(buyer.id, Decimal.new(eur_per_point), :immediately)
  end

  for membership_number <- ["MEMBER0001", "MEMBER0002"] do
    {:ok, _member} = Membership.enroll_member(membership_number)
  end
end

%{rows: buyers} = Repo.query!("SELECT id::text, name FROM buyers ORDER BY name")
for [id, name] <- buyers, do: IO.puts("Buyer #{id} #{name}")
