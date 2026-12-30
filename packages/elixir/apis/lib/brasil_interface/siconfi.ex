# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Siconfi do
  @moduledoc """
  Tesouro Nacional SICONFI ORDS client: entes, RREO, RGF and DCA (siconfi.R1 to R10).
  No key required.
  """

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Apis.Http
  alias BrasilInterface.Apis.Shape
  alias BrasilInterface.Apis.Text

  @base_url "https://apidatalake.tesouro.gov.br"
  @prefix "/ords/siconfi/tt"
  @max_pages 20
  @count_max 9_007_199_254_740_991
  @year_min 1
  @year_max 9999
  @entity_min 1
  @entity_max 9_999_999
  @powers ~w(E L J M D)
  @rreo_statements %{standard: "RREO", simplified: "RREO Simplificado"}
  @rgf_statements %{standard: "RGF", simplified: "RGF Simplificado"}
  @periodicities %{quadrimestral: "Q", semestral: "S"}

  @doc "Lists the federative entities registered in SICONFI (`/entes`)."
  @spec list_entities(keyword()) :: {:ok, [map()]} | {:error, Error.t()}
  def list_entities(opts \\ []) do
    fun = "siconfi.listEntities"

    with {:ok, client} <- Http.client(fun, @base_url, opts),
         {:ok, rows} <- fetch_all(client, fun, "#{@prefix}/entes") do
      Http.shaped(fun, fn -> Enum.map(rows, &entity_of(fun, &1)) end)
    end
  end

  @doc "Queries rows from the Summary Budget Execution Report (`/rreo`)."
  @spec get_rreo(term(), term(), term(), keyword()) :: {:ok, [map()]} | {:error, Error.t()}
  def get_rreo(year, period, entity_code, opts \\ []) do
    fun = "siconfi.getRreo"

    with {:ok, client, stmt, annex} <- rreo_opts(fun, opts),
         {:ok, y, p, e} <- rreo_args(fun, year, period, entity_code),
         {:ok, rows} <- fetch_all(client, fun, rreo_path(y, p, stmt, e, annex)) do
      Http.shaped(fun, fn -> Enum.map(rows, &rreo_of(fun, &1)) end)
    end
  end

  defp rreo_opts(fun, opts) do
    with {:ok, client, rest} <- split_client(fun, opts, [:statement_type, :annex]),
         {:ok, stmt} <-
           choice_opt(
             fun,
             "statementType",
             "siconfi.R4",
             Keyword.get(rest, :statement_type, :standard),
             @rreo_statements
           ),
         {:ok, annex} <- annex_opt(fun, Keyword.get(rest, :annex)) do
      {:ok, client, stmt, annex}
    end
  end

  defp rreo_args(fun, year, period, entity_code) do
    with {:ok, y} <- whole_arg(fun, "year", "siconfi.R4", year, @year_min, @year_max),
         {:ok, p} <- whole_arg(fun, "period", "siconfi.R4", period, 1, 6),
         {:ok, e} <-
           whole_arg(fun, "entityCode", "siconfi.R4", entity_code, @entity_min, @entity_max) do
      {:ok, y, p, e}
    end
  end

  @doc "Queries rows from the Fiscal Management Report (`/rgf`)."
  @spec get_rgf(term(), term(), term(), term(), keyword()) :: {:ok, [map()]} | {:error, Error.t()}
  def get_rgf(year, period, entity_code, power, opts \\ []) do
    fun = "siconfi.getRgf"

    with {:ok, client, per, stmt, annex} <- rgf_opts(fun, opts),
         {:ok, args} <- rgf_args(fun, year, period, entity_code, power, per),
         {:ok, rows} <- fetch_all(client, fun, rgf_path(args, per, stmt, annex)) do
      Http.shaped(fun, fn -> Enum.map(rows, &rgf_of(fun, &1)) end)
    end
  end

  defp rgf_opts(fun, opts) do
    with {:ok, client, rest} <- split_client(fun, opts, [:periodicity, :statement_type, :annex]),
         {:ok, per} <-
           choice_opt(
             fun,
             "periodicity",
             "siconfi.R5",
             Keyword.get(rest, :periodicity, :quadrimestral),
             @periodicities
           ),
         {:ok, stmt} <-
           choice_opt(
             fun,
             "statementType",
             "siconfi.R5",
             Keyword.get(rest, :statement_type, :standard),
             @rgf_statements
           ),
         {:ok, annex} <- annex_opt(fun, Keyword.get(rest, :annex)) do
      {:ok, client, per, stmt, annex}
    end
  end

  defp rgf_args(fun, year, period, entity_code, power, per) do
    p_max = if per == "Q", do: 3, else: 2

    with {:ok, y} <- whole_arg(fun, "year", "siconfi.R5", year, @year_min, @year_max),
         {:ok, p} <- whole_arg(fun, "period", "siconfi.R5", period, 1, p_max),
         {:ok, e} <-
           whole_arg(fun, "entityCode", "siconfi.R5", entity_code, @entity_min, @entity_max),
         {:ok, pw} <- power_arg(fun, power) do
      {:ok, {y, p, e, pw}}
    end
  end

  @doc "Queries rows from the Annual Accounts Statement (`/dca`)."
  @spec get_dca(term(), term(), keyword()) :: {:ok, [map()]} | {:error, Error.t()}
  def get_dca(year, entity_code, opts \\ []) do
    fun = "siconfi.getDca"

    with {:ok, client, rest} <- split_client(fun, opts, [:annex]),
         {:ok, annex} <- annex_opt(fun, Keyword.get(rest, :annex)),
         {:ok, y, e} <- dca_args(fun, year, entity_code),
         {:ok, rows} <- fetch_all(client, fun, dca_path(y, e, annex)) do
      Http.shaped(fun, fn -> Enum.map(rows, &dca_of(fun, &1)) end)
    end
  end

  defp dca_args(fun, year, entity_code) do
    with {:ok, y} <- whole_arg(fun, "year", "siconfi.R6", year, @year_min, @year_max),
         {:ok, e} <-
           whole_arg(fun, "entityCode", "siconfi.R6", entity_code, @entity_min, @entity_max) do
      {:ok, y, e}
    end
  end

  defp split_client(fun, opts, own_keys) when is_list(opts) do
    {own, client_opts} = Keyword.split(opts, own_keys)

    case Http.client(fun, @base_url, client_opts) do
      {:ok, client} -> {:ok, client, own}
      {:error, err} -> {:error, err}
    end
  end

  defp split_client(fun, _opts, _own_keys),
    do:
      {:error,
       Error.bad_argument(fun, "options", "C-OPT-1", "#{fun}: options must be a keyword list")}

  defp encode(value), do: URI.encode(value, &URI.char_unreserved?/1)

  defp rreo_path(y, p, stmt, e, nil),
    do:
      "#{@prefix}/rreo?an_exercicio=#{y}&nr_periodo=#{p}&co_tipo_demonstrativo=#{encode(stmt)}&id_ente=#{e}"

  defp rreo_path(y, p, stmt, e, annex),
    do: "#{rreo_path(y, p, stmt, e, nil)}&no_anexo=#{encode(annex)}"

  defp rgf_path({y, p, e, pw}, per, stmt, nil),
    do:
      "#{@prefix}/rgf?an_exercicio=#{y}&in_periodicidade=#{per}&nr_periodo=#{p}&co_tipo_demonstrativo=#{encode(stmt)}&co_poder=#{pw}&id_ente=#{e}"

  defp rgf_path(args, per, stmt, annex),
    do: "#{rgf_path(args, per, stmt, nil)}&no_anexo=#{encode(annex)}"

  defp dca_path(y, e, nil), do: "#{@prefix}/dca?an_exercicio=#{y}&id_ente=#{e}"
  defp dca_path(y, e, annex), do: "#{dca_path(y, e, nil)}&no_anexo=#{encode(annex)}"

  defp choice_opt(fun, field, rule, value, allowed) do
    case Map.fetch(allowed, value) do
      {:ok, mapped} -> {:ok, mapped}
      :error -> {:error, Error.bad_argument(fun, field, rule, "#{fun}: invalid #{field}")}
    end
  end

  defp whole_arg(_fun, _field, _rule, value, lo, hi)
       when is_integer(value) and value >= lo and value <= hi,
       do: {:ok, value}

  defp whole_arg(fun, field, rule, value, _lo, _hi) when is_integer(value),
    do: {:error, Error.bad_argument(fun, field, rule, "#{fun}: #{field} out of range")}

  defp whole_arg(fun, field, rule, _value, _lo, _hi),
    do: {:error, Error.bad_input(fun, field, rule, "#{fun}: #{field} must be an integer")}

  defp power_arg(fun, value) do
    cond do
      Text.over_cap?(value) ->
        {:error,
         Error.bad_argument(fun, "power", "siconfi.R5", "#{fun}: power is over 256 code points")}

      not is_binary(value) or not String.valid?(value) ->
        {:error, Error.bad_input(fun, "power", "siconfi.R5", "#{fun}: power is not valid text")}

      true ->
        trimmed = Text.trim(value)
        up = String.upcase(trimmed, :ascii)

        if up in @powers,
          do: {:ok, up},
          else:
            {:error,
             Error.bad_argument(
               fun,
               "power",
               "siconfi.R5",
               "#{fun}: power must be E, L, J, M or D"
             )}
    end
  end

  defp annex_opt(_fun, nil), do: {:ok, nil}

  defp annex_opt(fun, value) do
    cond do
      Text.over_cap?(value) ->
        {:error,
         Error.bad_argument(fun, "annex", "siconfi.R7", "#{fun}: annex is over 256 code points")}

      not is_binary(value) or not String.valid?(value) ->
        {:error,
         Error.bad_argument(fun, "annex", "siconfi.R7", "#{fun}: annex must be valid text")}

      true ->
        case Text.trim(value) do
          "" -> {:error, Error.bad_argument(fun, "annex", "siconfi.R7", "#{fun}: annex is empty")}
          trimmed -> {:ok, trimmed}
        end
    end
  end

  defp fetch_all(client, fun, path), do: do_fetch_all(client, fun, path, 0, 0, [])

  defp do_fetch_all(_client, fun, _path, _offset, @max_pages, _acc),
    do: {:error, Error.new(:upstream, fun, "#{fun}: too many pages", "siconfi.R2")}

  defp do_fetch_all(client, fun, path, offset, page, acc) do
    sep = if String.contains?(path, "?"), do: "&", else: "?"
    page_path = if offset == 0, do: path, else: "#{path}#{sep}offset=#{offset}"

    with {:ok, body} <- Http.get_json(client, page_path, nil, true, "siconfi.R9"),
         {:ok, items, has_more} <- unwrap_page(fun, body) do
      if has_more do
        do_fetch_all(client, fun, path, offset + length(items), page + 1, [items | acc])
      else
        pages = Enum.reverse([items | acc])
        {:ok, Enum.concat(pages)}
      end
    end
  end

  defp unwrap_page(fun, body) when is_map(body) do
    with {:ok, items} when is_list(items) <- Map.fetch(body, "items"),
         {:ok, has_more} when is_boolean(has_more) <- Map.fetch(body, "hasMore") do
      if has_more and items == [],
        do:
          {:error,
           Error.new(:upstream, fun, "#{fun}: empty page with hasMore=true", "siconfi.R2")},
        else: {:ok, items, has_more}
    else
      _other ->
        {:error,
         Error.new(:upstream, fun, "#{fun}: reply missing items or hasMore", "siconfi.R2")}
    end
  end

  defp unwrap_page(fun, _body),
    do:
      {:error, Error.new(:upstream, fun, "#{fun}: reply missing items or hasMore", "siconfi.R2")}

  defp whole(fun, raw, key) do
    text = Shape.decimal(fun, raw, key)

    if Regex.match?(~r/\A[0-9]+\z/, text) and String.to_integer(text) <= @count_max,
      do: String.to_integer(text),
      else: raise(Shape.mismatch(fun))
  end

  defp capital_of(fun, value) do
    case Text.trim(value) do
      "1" -> true
      "0" -> false
      _other -> raise Error.new(:upstream, fun, "#{fun}: invalid capital flag", "siconfi.R3")
    end
  end

  defp entity_of(fun, raw) do
    obj = Shape.object(fun, raw)

    %{
      ibge_code: whole(fun, obj, "cod_ibge"),
      name: Shape.text(fun, obj, "ente"),
      is_capital: capital_of(fun, Shape.text(fun, obj, "capital")),
      region: Shape.text(fun, obj, "regiao"),
      uf: Shape.optional_text(fun, obj, "uf"),
      sphere: Shape.text(fun, obj, "esfera"),
      year: whole(fun, obj, "exercicio"),
      population: whole(fun, obj, "populacao"),
      cnpj: Shape.text(fun, obj, "cnpj")
    }
  end

  defp rreo_of(fun, raw) do
    obj = Shape.object(fun, raw)

    %{
      year: whole(fun, obj, "exercicio"),
      statement_type: Shape.text(fun, obj, "demonstrativo"),
      period: whole(fun, obj, "periodo"),
      periodicity: Shape.text(fun, obj, "periodicidade"),
      institution: Shape.text(fun, obj, "instituicao"),
      ibge_code: whole(fun, obj, "cod_ibge"),
      uf: Shape.text(fun, obj, "uf"),
      population: whole(fun, obj, "populacao"),
      annex: Shape.text(fun, obj, "anexo"),
      sphere: Shape.text(fun, obj, "esfera"),
      label: Shape.text(fun, obj, "rotulo"),
      column: Shape.text(fun, obj, "coluna"),
      account_code: Shape.text(fun, obj, "cod_conta"),
      account: Shape.text(fun, obj, "conta"),
      value: Shape.decimal(fun, obj, "valor")
    }
  end

  defp rgf_of(fun, raw) do
    obj = Shape.object(fun, raw)

    %{
      year: whole(fun, obj, "exercicio"),
      period: whole(fun, obj, "periodo"),
      periodicity: Shape.text(fun, obj, "periodicidade"),
      institution: Shape.text(fun, obj, "instituicao"),
      ibge_code: whole(fun, obj, "cod_ibge"),
      uf: Shape.text(fun, obj, "uf"),
      power: Shape.text(fun, obj, "co_poder"),
      population: whole(fun, obj, "populacao"),
      annex: Shape.text(fun, obj, "anexo"),
      sphere: Shape.text(fun, obj, "esfera"),
      label: Shape.text(fun, obj, "rotulo"),
      column: Shape.text(fun, obj, "coluna"),
      account_code: Shape.text(fun, obj, "cod_conta"),
      account: Shape.text(fun, obj, "conta"),
      value: Shape.decimal(fun, obj, "valor")
    }
  end

  defp dca_of(fun, raw) do
    obj = Shape.object(fun, raw)

    %{
      year: whole(fun, obj, "exercicio"),
      institution: Shape.text(fun, obj, "instituicao"),
      ibge_code: whole(fun, obj, "cod_ibge"),
      uf: Shape.text(fun, obj, "uf"),
      annex: Shape.text(fun, obj, "anexo"),
      label: Shape.text(fun, obj, "rotulo"),
      column: Shape.text(fun, obj, "coluna"),
      account_code: Shape.text(fun, obj, "cod_conta"),
      account: Shape.text(fun, obj, "conta"),
      value: Shape.decimal(fun, obj, "valor"),
      population: whole(fun, obj, "populacao")
    }
  end
end
