defmodule PointsBank.Reporting.EmailNotifier do
  @moduledoc """
  Notifies buyers by email over SMTP.

  Every attempt has the same `Message-ID`. Some mail systems use it to hide duplicates,
  but SMTP does not require that, so a buyer may receive a message twice.
  """

  @behaviour PointsBank.Reporting.Notifier

  import Swoosh.Email

  require Logger

  alias PointsBank.Reporting.{Mailer, StatementReady}

  @impl true
  def deliver(%StatementReady{} = notification) do
    config = Application.fetch_env!(:points_bank, __MODULE__)
    email = build_email(notification, Keyword.fetch!(config, :from))

    # The SMTP client waits up to 20 minutes for each reply, which cannot be configured.
    task = Task.async(fn -> deliver_safely(email) end)

    case Task.yield(task, Keyword.fetch!(config, :timeout_ms)) ||
           Task.shutdown(task, :brutal_kill) do
      {:ok, {:ok, _receipt}} -> :ok
      {:ok, {:crashed, reason}} -> {:error, {:outcome_unknown, reason}}
      {:ok, {:error, reason}} -> {:error, {classify(reason), reason}}
      nil -> {:error, {:outcome_unknown, :timeout}}
    end
  end

  # A crash of the task would also end the calling job, before it could record the failure.
  # How far the client got is not known.
  defp deliver_safely(email) do
    Mailer.deliver(email)
  catch
    kind, reason ->
      Logger.error(Exception.format(kind, reason, __STACKTRACE__))
      {:crashed, {kind, reason}}
  end

  defp build_email(notification, from) do
    %{from: first_day, to: end_date} = notification.period
    last_day = Date.add(end_date, -1)
    [_, domain] = String.split(from, "@")

    new()
    |> from({"PointsBank", from})
    |> to({notification.buyer_name, notification.email})
    |> header("Message-ID", "<#{notification.id}@#{domain}>")
    |> subject("Your statement for #{first_day} to #{last_day} is ready")
    |> text_body("""
    Hello #{notification.buyer_name},

    Your PointsBank statement for #{first_day} to #{last_day} (UTC) is ready.

    Statement ID: #{notification.statement_id}
    """)
  end

  # `:send` errors happened while the message was being handed over. The next two happened
  # before that and concern the server or our access to it, so the message can still be
  # delivered once that is fixed.
  defp classify({:send, {:permanent_failure, _host, _reply}}), do: :permanent
  defp classify({:send, {:temporary_failure, _host, _reply}}), do: :temporary
  defp classify({:send, _connection_lost}), do: :outcome_unknown
  defp classify({:no_more_hosts, _failure}), do: :temporary
  defp classify({:retries_exceeded, _failure}), do: :temporary
  # The message could not be encoded.
  defp classify(_reason), do: :permanent
end
