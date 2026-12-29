defmodule PointsBank.Reporting.StatementPeriod do
  @moduledoc """
  Whole UTC days, including `from` and excluding `to`.

  December 2026 is `from` 2026-12-01 `to` 2027-01-01. The next period starts on the day
  this one ends, so consecutive periods have no gap or overlap.
  """

  @max_days 366

  @enforce_keys [:from, :to]
  defstruct [:from, :to]

  @type t :: %__MODULE__{from: Date.t(), to: Date.t()}

  @doc "Builds a period of 1 to #{@max_days} days from two dates, or two ISO 8601 strings."
  @spec new(term(), term()) :: {:ok, t()} | {:error, :invalid_period}
  def new(from, to) do
    with {:ok, from} <- parse_date(from),
         {:ok, to} <- parse_date(to),
         true <- Date.diff(to, from) in 1..@max_days do
      {:ok, %__MODULE__{from: from, to: to}}
    else
      _ -> {:error, :invalid_period}
    end
  end

  @spec starts_at(t()) :: DateTime.t()
  def starts_at(%__MODULE__{from: from}), do: midnight(from)

  @doc "The first moment after the period."
  @spec ends_at(t()) :: DateTime.t()
  def ends_at(%__MODULE__{to: to}), do: midnight(to)

  @doc "Whether the period has ended at the given moment."
  @spec closed?(t(), DateTime.t()) :: boolean()
  def closed?(%__MODULE__{} = period, at), do: not DateTime.before?(at, ends_at(period))

  defp parse_date(%Date{} = date), do: {:ok, date}
  defp parse_date(date) when is_binary(date), do: Date.from_iso8601(date)
  defp parse_date(_date), do: :error

  defp midnight(date), do: DateTime.new!(date, ~T[00:00:00.000000])
end
