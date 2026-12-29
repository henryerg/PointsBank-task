defmodule PointsBankWeb.Router do
  use PointsBankWeb, :router

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/api", PointsBankWeb do
    pipe_through :api

    get "/health", HealthController, :show

    scope "/v1" do
      get "/buyers", BuyerController, :index
      post "/buyers/:buyer_id/top-ups", TopUpController, :create
      get "/buyers/:buyer_id/balance", BuyerBalanceController, :show
      get "/buyers/:buyer_id/awards", AwardController, :index
      post "/buyers/:buyer_id/awards", AwardController, :create
      post "/buyers/:buyer_id/awards/:award_id/reversals", ReversalController, :create
      get "/buyers/:buyer_id/statements", StatementController, :show
      post "/buyers/:buyer_id/statements", StatementController, :create
      get "/members/:membership_number/balance", MemberBalanceController, :show
    end
  end
end
