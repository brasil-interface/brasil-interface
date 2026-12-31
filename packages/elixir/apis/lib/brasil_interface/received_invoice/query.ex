# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.ReceivedInvoice.Query do
  @moduledoc false
  # Checks the fields in their order, sends one query and reads the reply (receivedInvoice.R3, R4, R6).

  alias BrasilInterface.Apis.DocumentNumbers
  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Apis.Transport
  alias BrasilInterface.ReceivedInvoice.Certificates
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
  @states ~w(11 12 13 14 15 16 17 21 22 23 24 25 26 27 28 29 31 32 33 35 41 42 43 50 51 52 53)

  @doc "The value asked for, as sent, and the reply. `field` is the argument that the query is about, and `value` its value."
  @spec ask(map(), struct(), String.t(), term()) ::
          {:ok, String.t(), Reply.t()} | {:error, Error.t()}
  def ask(client, request, field, value) do
    fun = client.function

    with {:ok, chain} <-
           Certificates.read(fun, "certificatePem", "receivedInvoice.R2", request.certificate_pem),
         {:ok, key} <- Certificates.read_key(fun, request.private_key_pem),
         {:ok, asked, url, body} <- body(fun, request, field, value),
         # It needs two fields, so it comes after all of them (C-SIG-12).
         :ok <- Certificates.pair(fun, chain, key),
         client = with_tls(client, url, chain, key),
         {:ok, reply} <-
           Transport.request(client, @path, {@headers, body}, &Reply.read(&1, fun, field)) do
      {:ok, asked, reply}
    end
  end

  # The text to send, with the value asked for and the address of the environment.
  defp body(fun, request, field, value) do
    with {:ok, tax_id} <- tax_id_xml(fun, request.tax_id),
         {:ok, asked} <- asked(fun, field, value),
         {:ok, code, url} <- environment(fun, request.environment),
         {:ok, state} <- state_xml(fun, request.state_code) do
      query = "<tpAmb>#{code}</tpAmb>#{state}#{tax_id}#{query(field, asked)}"
      {:ok, asked, url, envelope(query)}
    end
  end

  defp with_tls(client, url, chain, key) do
    {roots, client} = Map.pop!(client, :roots)

    # In TLS 1.3 OTP leaves out a chain when the server names none of its issuers. It sends the certificate alone.
    # OTP tries the entries in this order for an RSA key, and from the last to the first for an EC or EdDSA one. The
    # chain must come first, since many servers name no authority and need it. So it is at both ends.
    whole = %{cert: chain, key: key}

    # No session is kept: one of a company could be used for the next one. OTP logs its alerts by default.
    options = [
      certs_keys: [whole, %{cert: [hd(chain)], key: key}, whole],
      reuse_sessions: false,
      log_level: :none
    ]

    if roots,
      do: Map.put(client, :tls, fn -> [cacerts: roots] ++ options end),
      else: Map.merge(client, %{base_url: url, tls: fn -> options end})
  end

  # Every value here has passed a pattern of digits and capital letters: none needs an escape.
  defp envelope(query) do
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
