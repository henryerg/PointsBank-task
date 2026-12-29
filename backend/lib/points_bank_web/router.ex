defmodule PointsBankWeb.Router do
  use PointsBankWeb, :router

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/api", PointsBankWeb do
    pipe_through :api

    get "/health", HealthController, :show
  end
end
