defmodule PointsBankWeb.IdempotencyKey do
  @moduledoc """
  Reads the `Idempotency-Key` request header.
  """

  import Plug.Conn, only: [get_req_header: 2]

  @doc "The key, or nil if the header is missing. Repeated headers give an invalid key."
  @spec from_header(Plug.Conn.t()) :: String.t() | nil
  def from_header(conn) do
    case get_req_header(conn, "idempotency-key") do
      [] -> nil
      [key] -> key
      _several -> ""
    end
  end
end
