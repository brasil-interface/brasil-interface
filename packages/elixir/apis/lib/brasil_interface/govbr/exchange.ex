# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Govbr.Exchange do
  @moduledoc false
  # The two requests of `exchange_code/2` (govbr.R4, govbr.R5).

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Apis.Http
  alias BrasilInterface.Apis.Transport

  # The most bytes of a reply.
  @max_body 1024 * 1024

  @doc "The ID token, not checked yet, and the key set of the issuer."
  @spec fetch(String.t(), String.t(), map(), term()) ::
          {:ok, String.t(), map()} | {:error, Error.t()}
  def fetch(fun, issuer, request, opts) do
    with {:ok, client} <- client_of(fun, issuer, opts),
         :ok <- same_state(fun, request),
         {:ok, token} <- token_of(client, request),
         {:ok, reply} <- Transport.request(client, "/jwk"),
         {:ok, key_set} <- object(fun, reply),
         do: {:ok, token, key_set}
  end

  # The issuer list is closed (govbr.R1), so base_url is no option here.
  defp client_of(fun, issuer, opts) do
    if Keyword.keyword?(opts) and Keyword.has_key?(opts, :base_url) do
      {:error,
       Error.bad_argument(
         fun,
         "base_url",
         "C-OPT-1",
         "#{fun}: base_url is not an option: use issuer"
       )}
    else
      with {:ok, client} <- Http.client(fun, issuer, opts),
           do: {:ok, %{client | max_body: @max_body}}
    end
  end

  defp same_state(_fun, %{state: state, expected_state: state}), do: :ok

  defp same_state(fun, _request),
    do:
      {:error,
       Error.bad_input(fun, "state", "govbr.R4", "#{fun}: state is not the one of this session")}

  # The ID token that gov.br gives for the code. A code works once, so there is no retry (govbr.R5).
  defp token_of(%{function: fun} = client, request) do
    headers = [
      {"authorization",
       "Basic " <> Base.encode64("#{request.client_id}:#{request.client_secret}")},
      {"content-type", "application/x-www-form-urlencoded"}
    ]

    form =
      URI.encode_query(
        grant_type: "authorization_code",
        code: request.code,
        redirect_uri: request.redirect_uri,
        code_verifier: request.code_verifier
      )

    with {:ok, reply} <- Transport.request(client, "/token", {headers, form}),
         {:ok, body} <- token_body(fun, reply) do
      case body do
        %{"id_token" => token} when is_binary(token) -> {:ok, token}
        _other -> refused(fun, :upstream, "govbr.R5", "the reply has no id_token")
      end
    end
  end

  defp token_body(fun, %{status: 400}),
    do: {:error, Error.bad_input(fun, "code", "govbr.R5", "#{fun}: gov.br refused the code")}

  defp token_body(fun, %{status: status}) when status in [401, 403],
    do: refused(fun, :auth, "govbr.R5", "HTTP #{status}")

  defp token_body(fun, reply), do: object(fun, reply)

  # The JSON object of a 200 reply, else upstream (govbr.R5).
  defp object(fun, %{status: 200, text: text}) do
    case Http.json(text) do
      body when is_map(body) -> {:ok, body}
      _other -> refused(fun, :upstream, "govbr.R5", "the reply is not a JSON object")
    end
  end

  defp object(fun, %{status: status}), do: refused(fun, :upstream, "govbr.R5", "HTTP #{status}")

  defp refused(fun, kind, rule, what), do: {:error, Error.new(kind, fun, "#{fun}: #{what}", rule)}
end
