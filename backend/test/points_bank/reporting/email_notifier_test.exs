defmodule PointsBank.Reporting.EmailNotifierTest do
  @moduledoc "The real adapter and SMTP client, against a mail server on localhost."

  # Changes the configuration of the mailer.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias PointsBank.Reporting.{EmailNotifier, Mailer, StatementPeriod, StatementReady}
  alias PointsBank.SmtpServer

  @notification %StatementReady{
    id: "statement-ready.1234",
    statement_id: "1234",
    buyer_name: "Café Müller",
    email: "accounts@buyer.example",
    period: %StatementPeriod{from: ~D[2026-01-01], to: ~D[2026-02-01]}
  }

  test "sends an email with a Message-ID that does not change" do
    for _ <- 1..2 do
      assert deliver_to(SmtpServer.start()) == :ok
      assert_received {:message, message}
      assert message =~ "Message-ID: <statement-ready.1234@points-bank.example>\r\n"
      assert message =~ "accounts@buyer.example"
      # The last day of the period, not the day after it.
      assert message =~ "Subject: Your statement for 2026-01-01 to 2026-01-31 is ready"
      assert message =~ "Statement ID: 1234"
    end
  end

  test "a refusal is temporary or permanent, as the server says" do
    for {replies, kind} <- [
          {%{mail: "421 shutting down"}, :temporary},
          {%{rcpt: "450 mailbox busy"}, :temporary},
          {%{message: "451 try again"}, :temporary},
          {%{rcpt: "550 no such user"}, :permanent},
          {%{message: "554 rejected"}, :permanent}
        ] do
      assert {:error, {^kind, _reason}} = deliver_to(SmtpServer.start(replies))
    end
  end

  test "an unreachable server is a temporary failure" do
    {:ok, socket} = :gen_tcp.listen(0, ip: {127, 0, 0, 1})
    {:ok, unused_port} = :inet.port(socket)
    :gen_tcp.close(socket)

    assert {:error, {:temporary, _reason}} = deliver_to(unused_port)
  end

  test "silence after the message was handed over leaves the outcome unknown" do
    assert deliver_to(SmtpServer.start(%{message: :silence})) ==
             {:error, {:outcome_unknown, :timeout}}

    # The server did receive it, which the client cannot know.
    assert_received {:message, _message}
  end

  test "a connection lost after the message was handed over leaves the outcome unknown" do
    assert {:error, {:outcome_unknown, _reason}} =
             deliver_to(SmtpServer.start(%{message: :close}))

    assert_received {:message, _message}
  end

  test "an address that cannot be encoded is a permanent failure" do
    for address <- ["a\0b@buyer.example", ~s("a@buyer.example)] do
      assert {:error, {:permanent, _reason}} = deliver_to(SmtpServer.start(), address)
    end
  end

  # Swoosh raises for a domain name that is not valid. A crash must not take the job with it,
  # because the failure would then never be recorded.
  test "a crash of the mail client is returned as an unknown outcome" do
    log =
      capture_log(fn ->
        assert {:error, {:outcome_unknown, _reason}} =
                 deliver_to(SmtpServer.start(), "accounts@buyer\u00A0.example")
      end)

    assert log =~ "bad_label"
  end

  defp deliver_to(port, address \\ @notification.email) do
    config = Application.fetch_env!(:points_bank, Mailer)
    Application.put_env(:points_bank, Mailer, Keyword.put(config, :port, port))
    on_exit(fn -> Application.put_env(:points_bank, Mailer, config) end)

    EmailNotifier.deliver(%{@notification | email: address})
  end
end
