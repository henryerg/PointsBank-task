defmodule PointsBankWeb do
  @moduledoc """
  The HTTP delivery mechanism. It translates requests and responses and holds no
  business rules.

      use PointsBankWeb, :router
      use PointsBankWeb, :controller
  """

  use Boundary, deps: [PointsBank], exports: [Endpoint]

  def router do
    quote do
      use Phoenix.Router, helpers: false

      import Plug.Conn
      import Phoenix.Controller
    end
  end

  def controller do
    quote do
      use Phoenix.Controller, formats: [:json]

      import Plug.Conn

      unquote(verified_routes())
    end
  end

  def verified_routes do
    quote do
      use Phoenix.VerifiedRoutes,
        endpoint: PointsBankWeb.Endpoint,
        router: PointsBankWeb.Router
    end
  end

  defmacro __using__(which) when is_atom(which) do
    apply(__MODULE__, which, [])
  end
end
