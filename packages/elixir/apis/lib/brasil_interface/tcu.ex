# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Tcu do
  @moduledoc """
  TCU Open Data: public rulings and debarred legal entities (CNPJ) (tcu.R1 to R9). No key.

  `base_url`, `timeout` (milliseconds) and `user_agent` are the client options (C-NET-5).
  """

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Apis.Http
  alias BrasilInterface.Apis.IsoDate
  alias BrasilInterface.Apis.Shape

  @rulings_base "https://dados-abertos.apps.tcu.gov.br"
  @rulings_path "/api/acordao/recupera-acordaos"
  @debarred_base "https://certidoes.apps.tcu.gov.br"
  @debarred_path "/api/publico/responsaveis-inidoneos"
  @max_offset 9_007_199_254_740_991
  @max_limit 100
  @br_date ~r/\A([0-9]{2})\/([0-9]{2})\/([0-9]{4})\z/

  @doc "List public TCU rulings with offset and limit pagination (tcu.R1 to R5, R9)."
  @spec list_rulings(term(), term(), [BrasilInterface.Apis.option()] | nil) ::
          {:ok, [map()]} | {:error, Error.t()}
  def list_rulings(offset, limit, opts \\ []) do
    fun = "tcu.listRulings"

    with {:ok, client} <- Http.client(fun, @rulings_base, opts),
         {:ok, start} <- check_int(fun, "offset", "tcu.R1", offset, 0, @max_offset),
         {:ok, count} <- check_int(fun, "limit", "tcu.R2", limit, 1, @max_limit),
         {:ok, body} <-
           Http.get_json(
             client,
             "#{@rulings_path}?inicio=#{start}&quantidade=#{count}",
             nil,
             false,
             "tcu.R5"
           ) do
      Http.shaped(fun, fn -> Shape.list(body, fun, &ruling(fun, &1)) end)
    end
  end

  @doc "Like `list_rulings/3`, raising on error."
  @spec list_rulings!(term(), term(), [BrasilInterface.Apis.option()] | nil) :: [map()]
  def list_rulings!(offset, limit, opts \\ []) do
    offset
    |> list_rulings(limit, opts)
    |> Error.unwrap!()
  end

  @doc "List debarred legal entities (CNPJ) sanctioned by TCU via POST (tcu.R6 to R8)."
  @spec list_debarred_companies([BrasilInterface.Apis.option()] | nil) ::
          {:ok, [map()]} | {:error, Error.t()}
  def list_debarred_companies(opts \\ []) do
    fun = "tcu.listDebarredCompanies"

    with {:ok, client} <- Http.client(fun, @debarred_base, opts),
         {:ok, reply} <- Http.post(client, @debarred_path, "{}") do
      decode_debarred(fun, reply)
    end
  end

  defp decode_debarred(fun, %{status: 404}),
    do: {:error, Error.new(:not_found, fun, "#{fun}: HTTP 404", "tcu.R8")}

  defp decode_debarred(fun, reply) do
    Http.shaped(fun, fn ->
      reply.text
      |> Http.json()
      |> Shape.list(fun, &debarred(fun, &1))
      |> Enum.reject(&is_nil/1)
    end)
  end

  @doc "Like `list_debarred_companies/1`, raising on error."
  @spec list_debarred_companies!([BrasilInterface.Apis.option()] | nil) :: [map()]
  def list_debarred_companies!(opts \\ []) do
    opts
    |> list_debarred_companies()
    |> Error.unwrap!()
  end

  defp check_int(fun, field, rule, value, _min, _max) when not is_integer(value),
    do: {:error, Error.bad_input(fun, field, rule, "#{fun}: #{field} must be an integer")}

  defp check_int(fun, field, rule, value, min, max) when value < min or value > max,
    do: {:error, Error.bad_argument(fun, field, rule, "#{fun}: #{field} out of range")}

  defp check_int(_fun, _field, _rule, value, _min, _max), do: {:ok, value}

  defp br_date(fun, map, field) do
    raw = Shape.text(fun, map, field)

    case Regex.run(@br_date, raw) do
      [_full, d, m, y] ->
        iso = "#{y}-#{m}-#{d}"
        if IsoDate.parse_day(iso) != nil, do: iso, else: raise(Shape.mismatch(fun))

      _other ->
        raise(Shape.mismatch(fun))
    end
  end

  defp opt_text(fun, map, field) do
    case Map.fetch(map, field) do
      {:ok, nil} -> nil
      {:ok, val} when is_binary(val) -> val
      _other -> raise(Shape.mismatch(fun))
    end
  end

  defp ruling(fun, item) do
    map = Shape.object(fun, item)

    %{
      key: Shape.text(fun, map, "key"),
      type: Shape.text(fun, map, "tipo"),
      year: Shape.text(fun, map, "anoAcordao"),
      title: Shape.text(fun, map, "titulo"),
      number: Shape.text(fun, map, "numeroAcordao"),
      minutes_number: opt_text(fun, map, "numeroAta"),
      panel: Shape.text(fun, map, "colegiado"),
      session_date: br_date(fun, map, "dataSessao"),
      rapporteur: Shape.text(fun, map, "relator"),
      status: Shape.text(fun, map, "situacao"),
      summary: opt_text(fun, map, "sumario"),
      file: opt_text(fun, map, "urlArquivo"),
      pdf: opt_text(fun, map, "urlArquivoPdf"),
      link: opt_text(fun, map, "urlAcordao")
    }
  end

  defp debarred(fun, item) do
    map = Shape.object(fun, item)

    if Shape.text(fun, map, "tipoRegistro") != "CNPJ" do
      nil
    else
      %{
        case_number: Shape.text(fun, map, "numeroProcessoFormatado"),
        name: Shape.text(fun, map, "nome"),
        cnpj: opt_text(fun, map, "numeroRegistro"),
        municipality: opt_text(fun, map, "municipio"),
        state: opt_text(fun, map, "uf"),
        ruling_number: Shape.text(fun, map, "numeroAcordaoFormatado"),
        ruling_date: br_date(fun, map, "dataAcordao"),
        final_judgment_date: br_date(fun, map, "dataTransitoEmJulgado"),
        sanction_end_date: br_date(fun, map, "dataFinalSancao"),
        deliberations: Shape.text(fun, map, "linkDeliberacoesProcesso"),
        tracking: Shape.text(fun, map, "linkAcompanhamentoProcesso")
      }
    end
  end
end
