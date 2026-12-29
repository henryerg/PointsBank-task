defmodule PointsBank.SmtpServer do
  @moduledoc """
  A mail server on localhost for one message, which misbehaves on request.

  `replies` replaces the reply to `:mail`, `:rcpt` or `:message`. A reply is a line,
  `:close` to drop the connection, or `:silence` to never answer. The starting process
  receives `{:message, content}` once the server has the whole message.
  """

  use Boundary, top_level?: true, check: [in: false, out: false]

  @doc "Starts the server and returns its port."
  def start(replies \\ %{}) do
    test = self()

    {:ok, listener} =
      :gen_tcp.listen(0, [:binary, packet: :line, active: false, ip: {127, 0, 0, 1}])

    {:ok, port} = :inet.port(listener)

    serve = fn ->
      {:ok, socket} = :gen_tcp.accept(listener)
      reply(socket, "220 test")
      serve(socket, replies, test)
    end

    # A test can start several servers.
    ExUnit.Callbacks.start_supervised!({Task, serve}, id: make_ref())

    port
  end

  defp serve(socket, replies, test) do
    case :gen_tcp.recv(socket, 0) do
      {:ok, "EHLO" <> _} -> answer(socket, "250 test", replies, test)
      {:ok, "MAIL" <> _} -> answer(socket, replies[:mail] || "250 ok", replies, test)
      {:ok, "RCPT" <> _} -> answer(socket, replies[:rcpt] || "250 ok", replies, test)
      {:ok, "DATA" <> _} -> receive_message(socket, replies, test)
      {:ok, "QUIT" <> _} -> reply(socket, "221 bye")
      {:error, :closed} -> :ok
    end
  end

  defp receive_message(socket, replies, test) do
    reply(socket, "354 go ahead")
    send(test, {:message, read_message(socket, "")})
    answer(socket, replies[:message] || "250 accepted", replies, test)
  end

  defp read_message(socket, message) do
    case :gen_tcp.recv(socket, 0) do
      {:ok, ".\r\n"} -> message
      {:ok, line} -> read_message(socket, message <> line)
    end
  end

  defp answer(socket, :close, _replies, _test), do: :gen_tcp.close(socket)
  defp answer(_socket, :silence, _replies, _test), do: Process.sleep(:infinity)

  defp answer(socket, line, replies, test) do
    reply(socket, line)
    serve(socket, replies, test)
  end

  defp reply(socket, line), do: :gen_tcp.send(socket, line <> "\r\n")
end
