# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Pncp do
  @moduledoc """
  PNCP (Portal Nacional de Contratações Públicas) public API client (pncp.R1 to R9).

  Endpoint discovery referenced `github.com/Mcp-Brasil/mcp-brasil` (MIT); no code was copied.
  """

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Apis.Http
  alias BrasilInterface.Pncp.Decode
  alias BrasilInterface.Pncp.Organ
  alias BrasilInterface.Pncp.Query
  alias BrasilInterface.Pncp.TenderPage

  @base_url "https://pncp.gov.br"
  @page_size 10

  @doc "Lists one page of public procurement notices published on PNCP."
  @spec list_tenders(term(), [BrasilInterface.Apis.option()] | nil) ::
          {:ok, TenderPage.t()} | {:error, Error.t()}
  def list_tenders(query, opts \\ []) do
    fun = "pncp.listTenders"

    with {:ok, client} <- Http.client(fun, @base_url, opts),
         {:ok, {start_d, end_d, modality, page}} <- Query.parse(fun, query),
         {:ok, reply} <- Http.get(client, tenders_path(start_d, end_d, modality, page)) do
      Decode.tenders(fun, reply)
    end
  end

  @doc "Looks up public metadata for a government organ by CNPJ, or nil on HTTP 404."
  @spec get_organ(term(), [BrasilInterface.Apis.option()] | nil) ::
          {:ok, Organ.t() | nil} | {:error, Error.t()}
  def get_organ(cnpj, opts \\ []) do
    fun = "pncp.getOrgan"

    with {:ok, client} <- Http.client(fun, @base_url, opts),
         {:ok, digits} <- Query.cnpj(fun, cnpj),
         {:ok, reply} <- Http.get(client, "/api/pncp/v1/orgaos/#{digits}", {"cnpj", "pncp.R5"}) do
      Decode.organ(fun, reply)
    end
  end

  defp tenders_path(start_d, end_d, modality, page) do
    "/api/consulta/v1/contratacoes/publicacao" <>
      "?dataInicial=#{start_d}&dataFinal=#{end_d}" <>
      "&codigoModalidadeContratacao=#{modality}&pagina=#{page}&tamanhoPagina=#{@page_size}"
  end
end
