defmodule PointsBank.Reporting.Notifier do
  @moduledoc """
  The port through which buyers are notified. Adapters are chosen in the configuration.

  An adapter must return within a bounded time and say what is known about the outcome:

  | Error | Meaning | Worth repeating |
  |---|---|---|
  | `temporary` | Not delivered. The service is down, unreachable or refused for now | yes |
  | `outcome_unknown` | The service stopped answering and may have delivered it | yes, may duplicate |
  | `permanent` | The service will never deliver this message | no |
  """

  alias PointsBank.Reporting.StatementReady

  @type error :: {:temporary | :outcome_unknown | :permanent, reason :: term()}

  @callback deliver(StatementReady.t()) :: :ok | {:error, error()}
end
