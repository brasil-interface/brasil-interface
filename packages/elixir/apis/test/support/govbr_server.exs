defmodule BrasilInterface.Apis.GovbrServer do
  # The keys, the token parts and the local server of the gov.br login tests. test_helper.exs loads this file.
  alias BrasilInterface.Apis.WireServer

  @spec json64(term()) :: String.t()
  def json64(value) when is_map(value) do
    value
    |> Map.reject(fn {_key, item} -> item == :absent end)
    |> JSON.encode!()
    |> b64()
  end

  def json64(value), do: b64(JSON.encode!(value))
  @spec b64(binary()) :: String.t()
  def b64(bytes), do: Base.url_encode64(bytes, padding: false)

  @spec new_key(pos_integer()) :: tuple()
  def new_key(bits), do: :public_key.generate_key({:rsa, bits, 65_537})

  # The fields of an :RSAPrivateKey record: the version, the modulus, the public exponent and more.
  @spec public(tuple()) :: tuple()
  def public(key), do: {:RSAPublicKey, elem(key, 2), elem(key, 3)}

  @spec jwk(tuple()) :: map()
  def jwk(key) do
    {:RSAPublicKey, modulus, exponent} = public(key)

    %{
      "kty" => "RSA",
      "kid" => "rsa1",
      "use" => "sig",
      "alg" => "RS256",
      "n" => b64(:binary.encode_unsigned(modulus)),
      "e" => b64(:binary.encode_unsigned(exponent))
    }
  end

  # A server on a free port of 127.0.0.1 that reports each request to the test. `token` makes the ID token from
  # the issuer; `replies` replaces a whole reply, and an empty one is never sent. Gives the issuer.
  @spec serve(tuple(), (String.t() -> term()) | nil, keyword(binary())) :: String.t()
  def serve(key, token, replies \\ []) do
    parent = self()

    {:ok, socket} =
      :gen_tcp.listen(0, [:binary, active: false, reuseaddr: true, ip: {127, 0, 0, 1}])

    {:ok, port} = :inet.port(socket)
    issuer = "http://127.0.0.1:#{port}/"

    replies =
      Map.new(
        token:
          replies[:token] ||
            WireServer.response("200 OK", JSON.encode!(%{id_token: token.(issuer)})),
        jwk: replies[:jwk] || WireServer.response("200 OK", JSON.encode!(%{keys: [jwk(key)]}))
      )

    # Linked to the test process, so it ends with the test and closes the socket.
    server = spawn_link(fn -> accept(parent, replies) end)
    :ok = :gen_tcp.controlling_process(socket, server)
    send(server, {:socket, socket})
    issuer
  end

  defp accept(parent, replies) do
    receive do
      {:socket, socket} -> answer(socket, parent, replies)
    end
  end

  defp answer(socket, parent, replies) do
    {:ok, conn} = :gen_tcp.accept(socket)
    {line, head, body} = read_request(conn, "")
    send(parent, {:request, {line, head, body}})

    case if(line == "GET /jwk", do: replies.jwk, else: replies.token) do
      "" -> :gen_tcp.recv(conn, 0)
      reply -> :gen_tcp.send(conn, reply)
    end

    :gen_tcp.close(conn)
    answer(socket, parent, replies)
  end

  defp read_request(conn, bytes) do
    with [head, body] <- String.split(bytes, "\r\n\r\n", parts: 2),
         true <- byte_size(body) >= content_length(head) do
      [line | _headers] = String.split(head, " HTTP/1.1\r\n", parts: 2)
      {line, head <> "\r\n", body}
    else
      _more ->
        {:ok, piece} = :gen_tcp.recv(conn, 0)
        read_request(conn, bytes <> piece)
    end
  end

  defp content_length(head) do
    case Regex.run(~r/content-length: ([0-9]+)/i, head) do
      [_all, count] -> String.to_integer(count)
      nil -> 0
    end
  end

  @spec requests() :: [{String.t(), String.t(), String.t()}]
  def requests do
    receive do
      {:request, request} -> [request | requests()]
    after
      0 -> []
    end
  end
end
