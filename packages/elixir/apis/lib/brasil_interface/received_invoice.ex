# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.ReceivedInvoice do
  @moduledoc """
  The invoices (NF-e) and events that the tax authority keeps for a company, from `NFeDistribuicaoDFe`
  (`receivedInvoice.R1` to `R10`). It needs the company's own ICP-Brasil certificate.

  The options are `timeout`, for the whole request, and `user_agent`. For a fake server only, `base_url` is
  `https://127.0.0.1:<port>/`, and `server_ca_pem` the only root trusted for it. Nothing is retried.
  """

  alias BrasilInterface.Apis.DocumentNumbers
  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Apis.Http
  alias BrasilInterface.Apis.Transport
  alias BrasilInterface.ReceivedInvoice.Certificates
  alias BrasilInterface.ReceivedInvoice.Document
  alias BrasilInterface.ReceivedInvoice.GetByKeyRequest
  alias BrasilInterface.ReceivedInvoice.GetByNsuRequest
  alias BrasilInterface.ReceivedInvoice.ListSinceRequest
  alias BrasilInterface.ReceivedInvoice.Page
  alias BrasilInterface.ReceivedInvoice.Reply

  @production "https://www1.nfe.fazenda.gov.br"
  @test "https://hom1.nfe.fazenda.gov.br"
  @path "/NFeDistribuicaoDFe/NFeDistribuicaoDFe.asmx"
  @soap "http://schemas.xmlsoap.org/soap/envelope/"
  @wsdl "http://www.portalfiscal.inf.br/nfe/wsdl/NFeDistribuicaoDFe"
  @nfe "http://www.portalfiscal.inf.br/nfe"
  @headers [
    {"content-type", "text/xml; charset=utf-8"},
    # SOAP 1.1, section 6.1.1, wants this header.
    {"soapaction", ~s("#{@wsdl}/nfeDistDFeInteresse")}
  ]
  # receivedInvoice.R4
  @max_reply 16 * 1024 * 1024
  @states ~w(11 12 13 14 15 16 17 21 22 23 24 25 26 27 28 29 31 32 33 35 41 42 43 50 51 52 53)

  @typedoc "An option of the three functions."
  @type option ::
          {:timeout, pos_integer()}
          | {:user_agent, String.t()}
          | {:base_url, String.t()}
          | {:server_ca_pem, String.t()}

  @doc """
  The next documents after an NSU, at most 50.

  Keep `last_nsu` and send it as the next `after_nsu`. When `has_more` is false, wait one hour: a call before that,
  or out of order, blocks the CNPJ for one hour, and each call during the block starts the hour again. After 60 days
  without a call for a CPF or a base CNPJ (its first 8 characters) the service stops giving it NSU, and what comes
  until the next call never gets one (`receivedInvoice.R7`).
  """
  @spec list_since(ListSinceRequest.t(), [option()]) :: {:ok, Page.t()} | {:error, Error.t()}
  def list_since(request, opts \\ []) do
    fun = "receivedInvoice.listSince"

    with {:ok, client} <- client(fun, opts),
         :ok <- of_type(fun, request, ListSinceRequest),
         {:ok, _asked, reply} <- ask(client, request, "afterNsu", after_nsu(request)) do
      page(fun, reply)
    end
  end

  defp after_nsu(%{after_nsu: nil}), do: "0"
  defp after_nsu(request), do: request.after_nsu

  defp page(fun, %{last_nsu: last, max_nsu: max}) when last == nil or max == nil,
    do: Reply.bad_shape(fun)

  # Only a 138 has documents: after a 137 the caller waits, whatever its numbers.
  defp page(_fun, reply) do
    behind? = String.to_integer(reply.last_nsu) < String.to_integer(reply.max_nsu)
    {:ok, struct!(Page, Map.put(reply, :has_more, reply.documents != [] and behind?))}
  end

  @doc """
  The document of one NSU, or nil when there is none.

  The service allows 20 calls an hour: count the ones of `get_by_nsu/2` and `get_by_key/2` together
  (`receivedInvoice.R7`).
  """
  @spec get_by_nsu(GetByNsuRequest.t(), [option()]) ::
          {:ok, Document.t() | nil} | {:error, Error.t()}
  def get_by_nsu(request, opts \\ []) do
    fun = "receivedInvoice.getByNsu"

    with {:ok, client} <- client(fun, opts),
         :ok <- of_type(fun, request, GetByNsuRequest),
         {:ok, asked, reply} <- ask(client, request, "nsu", request.nsu) do
      document = List.first(reply.documents)

      if document == nil or document.nsu == nil or same_number?(document.nsu, asked),
        do: {:ok, document},
        else: Reply.bad_shape(fun)
    end
  end

  # 7 is 000000000000007.
  defp same_number?(nsu, asked),
    do:
      Regex.match?(~r/\A[0-9]+\z/, nsu) and
        String.trim_leading(nsu, "0") == String.trim_leading(asked, "0")

  @doc """
  The invoice of one key, or nil when there is none.

  The service allows 20 calls an hour: count the ones of `get_by_nsu/2` and `get_by_key/2` together
  (`receivedInvoice.R7`).
  """
  @spec get_by_key(GetByKeyRequest.t(), [option()]) ::
          {:ok, Document.t() | nil} | {:error, Error.t()}
  def get_by_key(request, opts \\ []) do
    fun = "receivedInvoice.getByKey"

    with {:ok, client} <- client(fun, opts),
         :ok <- of_type(fun, request, GetByKeyRequest),
         {:ok, asked, reply} <- ask(client, request, "key", request.key) do
      document = List.first(reply.documents)

      if document == nil or document.key in [nil, asked],
        do: {:ok, document},
        else: Reply.bad_shape(fun)
    end
  end

  # The options. The address is one of a closed list (receivedInvoice.R1). Without base_url it is the one of the
  # environment, a field, checked after these.
  defp client(fun, opts) do
    {root, opts} =
      if Keyword.keyword?(opts), do: Keyword.pop(opts, :server_ca_pem), else: {nil, opts}

    with {:ok, client} <- Http.client(fun, @production, opts),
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
      else: bad(fun, "baseUrl", "receivedInvoice.R1", "must be https://127.0.0.1:<port>/")
  end

  defp together(fun, base_url, root) do
    if is_nil(base_url) == is_nil(root),
      do: :ok,
      else: bad(fun, "serverCaPem", "receivedInvoice.R1", "goes with baseUrl")
  end

  defp roots(_fun, nil), do: {:ok, nil}
  defp roots(fun, root), do: Certificates.read(fun, "serverCaPem", "receivedInvoice.R1", root)

  defp of_type(_fun, %module{}, module), do: :ok

  defp of_type(fun, _other, module),
    do: bad(fun, "request", "receivedInvoice.R3", "must be a #{inspect(module)}")

  # Checks the fields in their order, sends one query and reads the reply (receivedInvoice.R3, R4, R6).
  defp ask(client, request, field, value) do
    fun = client.function

    with {:ok, chain} <-
           Certificates.read(fun, "certificatePem", "receivedInvoice.R2", request.certificate_pem),
         {:ok, key} <- Certificates.read_key(fun, request.private_key_pem),
         {:ok, tax_id} <- tax_id_xml(fun, request.tax_id),
         {:ok, asked} <- asked(fun, field, value),
         {:ok, code, url} <- environment(fun, request.environment),
         {:ok, state} <- state_xml(fun, request.state_code),
         # It needs two fields, so it comes after all of them (C-SIG-12).
         :ok <- Certificates.pair(fun, chain, key),
         body = body("<tpAmb>#{code}</tpAmb>#{state}#{tax_id}#{query(field, asked)}"),
         client = with_tls(client, url, chain, key),
         {:ok, reply} <-
           Transport.request(client, @path, {@headers, body}, &Reply.read(&1, fun, field)) do
      {:ok, asked, reply}
    end
  end

  defp with_tls(client, url, chain, key) do
    {roots, client} = Map.pop!(client, :roots)

    # No session is kept: one of a company could be used for the next one. OTP logs its alerts by default.
    options = [
      certs_keys: [%{cert: chain, key: key}],
      reuse_sessions: false,
      log_level: :none
    ]

    if roots,
      do: Map.put(client, :tls, fn -> [cacerts: roots] ++ options end),
      else: Map.merge(client, %{base_url: url, tls: fn -> options end})
  end

  # Every value here has passed a pattern of digits and capital letters: none needs an escape.
  defp body(query) do
    ~s(<?xml version="1.0" encoding="utf-8"?><soap:Envelope xmlns:soap="#{@soap}"><soap:Body>) <>
      ~s(<nfeDistDFeInteresse xmlns="#{@wsdl}"><nfeDadosMsg><distDFeInt xmlns="#{@nfe}" versao="1.01">) <>
      query <>
      "</distDFeInt></nfeDadosMsg></nfeDistDFeInteresse></soap:Body></soap:Envelope>"
  end

  defp query("afterNsu", nsu), do: "<distNSU><ultNSU>#{nsu}</ultNSU></distNSU>"
  defp query("nsu", nsu), do: "<consNSU><NSU>#{nsu}</NSU></consNSU>"
  defp query("key", key), do: "<consChNFe><chNFe>#{key}</chNFe></consChNFe>"

  # The check digits of an all-zero CNPJ are right, but no company has it.
  defp tax_id_xml(fun, value) do
    cnpj = DocumentNumbers.cnpj(value)
    cpf = DocumentNumbers.cpf(value)

    cond do
      cnpj != nil and cnpj != "00000000000000" -> {:ok, "<CNPJ>#{cnpj}</CNPJ>"}
      cpf != nil -> {:ok, "<CPF>#{cpf}</CPF>"}
      true -> bad_input(fun, "taxId", "is not a valid CNPJ or CPF")
    end
  end

  defp asked(fun, "key", value) do
    case DocumentNumbers.nfe_key(value) do
      <<_before::binary-size(20), "55", _after::binary>> = key -> {:ok, key}
      _bad -> bad_input(fun, "key", "is not a valid key of model 55")
    end
  end

  defp asked(fun, field, value) do
    if is_binary(value) and Regex.match?(~r/\A[0-9]{1,15}\z/, value),
      do: {:ok, String.pad_leading(value, 15, "0")},
      else: bad(fun, field, "receivedInvoice.R3", "must be text of 1 to 15 digits")
  end

  defp environment(_fun, given) when given in [nil, :production], do: {:ok, 1, @production}
  defp environment(_fun, :test), do: {:ok, 2, @test}

  defp environment(fun, _other),
    do: bad(fun, "environment", "receivedInvoice.R1", "must be :production or :test")

  defp state_xml(_fun, nil), do: {:ok, ""}
  defp state_xml(_fun, code) when code in @states, do: {:ok, "<cUFAutor>#{code}</cUFAutor>"}

  defp state_xml(fun, _other),
    do: bad(fun, "stateCode", "receivedInvoice.R3", "must be the IBGE code of a state")

  defp bad(fun, field, rule, what),
    do: {:error, Error.bad_argument(fun, field, rule, "#{fun}: #{field} #{what}")}

  defp bad_input(fun, field, what),
    do: {:error, Error.bad_input(fun, field, "receivedInvoice.R3", "#{fun}: #{field} #{what}")}
end
