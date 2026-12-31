# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.ReceivedInvoice.Client do
  @moduledoc false
  # The options. The address is one of a closed list (receivedInvoice.R1). Without base_url it is the one of the
  # environment, a field, checked after these.

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Apis.Http
  alias BrasilInterface.ReceivedInvoice.Certificates

  @rule "receivedInvoice.R1"
  @default "https://www1.nfe.fazenda.gov.br"
  # receivedInvoice.R4
  @max_reply 16 * 1024 * 1024

  @typedoc "What Transport.request/4 needs, and the only roots to trust, or nil for the ones of the platform."
  @type t :: %{
          accept: String.t(),
          base_url: String.t(),
          function: String.t(),
          max_body: pos_integer(),
          roots: [binary()] | nil,
          timeout: pos_integer(),
          user_agent: String.t()
        }

  @doc "The checked options."
  @spec new(String.t(), keyword()) :: {:ok, t()} | {:error, Error.t()}
  def new(fun, opts) do
    {root, opts} =
      if Keyword.keyword?(opts), do: Keyword.pop(opts, :server_ca_pem), else: {nil, opts}

    with {:ok, client} <- Http.client(fun, @default, opts),
         base_url = opts[:base_url],
         :ok <- fake_server(fun, base_url),
         :ok <- together(fun, base_url, root),
         {:ok, roots} <- roots(fun, root) do
      {:ok, Map.merge(client, %{roots: roots, accept: "text/xml", max_body: @max_reply})}
    end
  end

  # Http.client/3 has checked the port.
  defp fake_server(fun, base_url) do
    if base_url == nil or Regex.match?(~r|\Ahttps://127\.0\.0\.1:[1-9][0-9]{0,4}/\z|, base_url),
      do: :ok,
      else: bad(fun, "baseUrl", "must be https://127.0.0.1:<port>/")
  end

  defp together(fun, base_url, root) do
    if is_nil(base_url) == is_nil(root),
      do: :ok,
      else: bad(fun, "serverCaPem", "goes with baseUrl")
  end

  defp roots(_fun, nil), do: {:ok, nil}
  defp roots(fun, root), do: Certificates.read(fun, "serverCaPem", @rule, root)

  defp bad(fun, field, what),
    do: {:error, Error.bad_argument(fun, field, @rule, "#{fun}: #{field} #{what}")}
end
