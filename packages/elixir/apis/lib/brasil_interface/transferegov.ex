# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Transferegov do
  @moduledoc """
  TransfereGov special transfer action plans without bank data (transferegov.R1 to R8).

  `base_url`, `timeout` (milliseconds) and `user_agent` are the client options (C-NET-5).
  """

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Apis.Http
  alias BrasilInterface.Apis.Text
  alias BrasilInterface.Transferegov.ActionPlanPage
  alias BrasilInterface.Transferegov.ActionPlanQuery

  @base_url "https://api.transferegov.gestao.gov.br"
  @resource "/transferenciasespeciais/plano_acao_especial"
  @page_size 100
  @year_min 2020
  @year_max 9999
  @page_max 1_000_000
  @cnpj_re ~r/\A[0-9A-Za-z]{12}[0-9]{2}\z/
  @select Enum.join(
            [
              "id_plano_acao",
              "codigo_plano_acao",
              "ano_plano_acao",
              "modalidade_plano_acao",
              "situacao_plano_acao",
              "cnpj_beneficiario_plano_acao",
              "nome_beneficiario_plano_acao",
              "uf_beneficiario_plano_acao",
              "nome_parlamentar_emenda_plano_acao",
              "ano_emenda_parlamentar_plano_acao",
              "codigo_parlamentar_emenda_plano_acao",
              "sequencial_emenda_parlamentar_plano_acao",
              "numero_emenda_parlamentar_plano_acao",
              "codigo_emenda_parlamentar_formatado_plano_acao",
              "codigo_descricao_areas_politicas_publicas_plano_acao",
              "descricao_programacao_orcamentaria_plano_acao",
              "motivo_impedimento_plano_acao",
              "valor_custeio_plano_acao",
              "valor_investimento_plano_acao",
              "id_programa"
            ],
            ","
          )

  @doc "Lists special transfer action plans without bank, branch or account fields."
  @spec list_action_plans(term(), [BrasilInterface.Apis.option()] | nil) ::
          {:ok, ActionPlanPage.t()} | {:error, Error.t()}
  def list_action_plans(query, opts \\ []) do
    fun = "transferegov.listActionPlans"

    with {:ok, client} <- Http.client(fun, @base_url, opts),
         {:ok, {year, cnpj, page}} <- check_query(fun, query),
         {:ok, body} <-
           Http.get_json(client, path(year, cnpj, page), nil, true, "transferegov.R6") do
      Http.shaped(fun, fn -> ActionPlanPage.decode(fun, body, @page_size) end)
    end
  end

  @doc "Like `list_action_plans/2`, raising on error."
  @spec list_action_plans!(term(), [BrasilInterface.Apis.option()] | nil) :: ActionPlanPage.t()
  def list_action_plans!(query, opts \\ []) do
    query
    |> list_action_plans(opts)
    |> Error.unwrap!()
  end

  defp check_query(fun, %ActionPlanQuery{} = query) do
    with {:ok, year} <- opt_whole(fun, "year", query.year, @year_min, @year_max),
         {:ok, cnpj} <- opt_cnpj(fun, query.beneficiary_cnpj),
         {:ok, page} <- opt_whole(fun, "page", query.page, 1, @page_max) do
      {:ok, {year, cnpj, page || 1}}
    end
  end

  defp check_query(fun, _other),
    do:
      {:error,
       Error.bad_argument(fun, "query", "transferegov.R1", "#{fun}: query must be an object")}

  defp opt_whole(_fun, _field, nil, _min, _max), do: {:ok, nil}

  defp opt_whole(fun, field, value, min, max) do
    whole =
      cond do
        is_integer(value) -> value
        is_float(value) and Float.floor(value) == value -> trunc(value)
        true -> nil
      end

    cond do
      is_nil(whole) ->
        {:error,
         Error.bad_argument(fun, field, "transferegov.R1", "#{fun}: #{field} must be an integer")}

      whole < min or whole > max ->
        {:error,
         Error.bad_argument(
           fun,
           field,
           "transferegov.R1",
           "#{fun}: #{field} must be between #{min} and #{max}"
         )}

      true ->
        {:ok, whole}
    end
  end

  defp opt_cnpj(_fun, nil), do: {:ok, nil}

  defp opt_cnpj(fun, value) do
    cond do
      not is_binary(value) or not String.valid?(value) ->
        {:error,
         Error.bad_argument(
           fun,
           "beneficiaryCnpj",
           "transferegov.R1",
           "#{fun}: beneficiaryCnpj is not valid text"
         )}

      Text.over_cap?(value) ->
        {:error,
         Error.bad_argument(
           fun,
           "beneficiaryCnpj",
           "transferegov.R1",
           "#{fun}: beneficiaryCnpj is over 256 code points"
         )}

      true ->
        cleaned =
          value
          |> Text.trim()
          |> String.replace(~r/[.\/\- ]/, "")

        if Regex.match?(@cnpj_re, cleaned) do
          {:ok, String.upcase(cleaned, :ascii)}
        else
          {:error,
           Error.bad_argument(
             fun,
             "beneficiaryCnpj",
             "transferegov.R1",
             "#{fun}: beneficiaryCnpj must be 14 alphanumeric characters ending in 2 digits"
           )}
        end
    end
  end

  defp path(year, cnpj, page) do
    params =
      ["select=#{@select}"] ++
        if(year, do: ["ano_plano_acao=eq.#{year}"], else: []) ++
        if(cnpj, do: ["cnpj_beneficiario_plano_acao=eq.#{cnpj}"], else: []) ++
        [
          "order=id_plano_acao.asc",
          "limit=#{@page_size + 1}",
          "offset=#{(page - 1) * @page_size}"
        ]

    "#{@resource}?#{Enum.join(params, "&")}"
  end
end
