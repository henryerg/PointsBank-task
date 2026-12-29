defmodule PointsBank.Membership.MembershipNumber do
  @moduledoc """
  The number that identifies a member to buyers: 6 to 20 letters and digits.

  Surrounding spaces and letter case do not matter, so `" ab123456 "` and `"AB123456"`
  are the same number.
  """

  @format ~r/\A[A-Z0-9]{6,20}\z/

  @spec parse(term()) :: {:ok, String.t()} | {:error, :invalid_membership_number}
  def parse(value) when is_binary(value) do
    number = value |> String.trim() |> String.upcase(:ascii)

    if number =~ @format, do: {:ok, number}, else: {:error, :invalid_membership_number}
  end

  def parse(_value), do: {:error, :invalid_membership_number}
end
