# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Camara do
  @moduledoc """
  Câmara dos Deputados Dados Abertos API v2 client (camara.R1 to R10).
  """

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Apis.Http
  alias BrasilInterface.Apis.Shape
  alias BrasilInterface.Apis.Text
  alias BrasilInterface.Camara.Bill
  alias BrasilInterface.Camara.BillPage
  alias BrasilInterface.Camara.Deputy
  alias BrasilInterface.Camara.DeputySummary

  @base_url "https://dadosabertos.camara.leg.br"
  @max_id 9_007_199_254_740_991
  @min_year 1900
  @max_year 2199

  @spec list_deputies(term(), [BrasilInterface.Apis.option()] | nil) ::
          {:ok, [DeputySummary.t()]} | {:error, Error.t()}
  def list_deputies(uf, opts \\ []) do
    fun = "camara.listDeputies"

    with {:ok, client} <- Http.client(fun, @base_url, opts),
         {:ok, code} <- Text.uf(fun, uf),
         path = "/api/v2/deputados?siglaUf=#{code}&itens=100&ordem=ASC&ordenarPor=nome",
         {:ok, body} <- Http.get_json(client, path, nil, true, "camara.R8") do
      Http.shaped(fun, fn -> Shape.list(dados(fun, body), fun, &DeputySummary.read(fun, &1)) end)
    end
  end

  @spec list_deputies!(term(), [BrasilInterface.Apis.option()] | nil) :: [DeputySummary.t()]
  def list_deputies!(uf, opts \\ []) do
    uf
    |> list_deputies(opts)
    |> Error.unwrap!()
  end

  @spec get_deputy(term(), [BrasilInterface.Apis.option()] | nil) ::
          {:ok, Deputy.t() | nil} | {:error, Error.t()}
  def get_deputy(deputy_id, opts \\ []) do
    fetch_one(
      "camara.getDeputy",
      "deputyId",
      deputy_id,
      "/api/v2/deputados/",
      opts,
      &Deputy.read/2
    )
  end

  @spec get_deputy!(term(), [BrasilInterface.Apis.option()] | nil) :: Deputy.t() | nil
  def get_deputy!(deputy_id, opts \\ []) do
    deputy_id
    |> get_deputy(opts)
    |> Error.unwrap!()
  end

  @spec list_bills(term(), term(), term(), [BrasilInterface.Apis.option()] | nil) ::
          {:ok, BillPage.t()} | {:error, Error.t()}
  def list_bills(bill_type, year, page \\ 1, opts \\ []) do
    fun = "camara.listBills"

    with {:ok, client} <- Http.client(fun, @base_url, opts),
         {:ok, kind} <- bill_type_of(fun, bill_type),
         {:ok, valid_year} <- check_int(fun, "year", year, @min_year, @max_year, "camara.R3"),
         {:ok, valid_page} <- check_page(fun, page),
         path =
           "/api/v2/proposicoes?siglaTipo=#{kind}&ano=#{valid_year}&pagina=#{valid_page}&itens=100&ordem=ASC&ordenarPor=id",
         {:ok, body} <- Http.get_json(client, path, nil, true, "camara.R8") do
      Http.shaped(fun, fn -> BillPage.read(fun, body) end)
    end
  end

  @spec list_bills!(term(), term(), term(), [BrasilInterface.Apis.option()] | nil) :: BillPage.t()
  def list_bills!(bill_type, year, page \\ 1, opts \\ []) do
    bill_type
    |> list_bills(year, page, opts)
    |> Error.unwrap!()
  end

  @spec get_bill(term(), [BrasilInterface.Apis.option()] | nil) ::
          {:ok, Bill.t() | nil} | {:error, Error.t()}
  def get_bill(bill_id, opts \\ []) do
    fetch_one("camara.getBill", "billId", bill_id, "/api/v2/proposicoes/", opts, &Bill.read/2)
  end

  @spec get_bill!(term(), [BrasilInterface.Apis.option()] | nil) :: Bill.t() | nil
  def get_bill!(bill_id, opts \\ []) do
    bill_id
    |> get_bill(opts)
    |> Error.unwrap!()
  end

  defp fetch_one(fun, field, raw_id, prefix, opts, reader) do
    with {:ok, client} <- Http.client(fun, @base_url, opts),
         {:ok, id} <- check_int(fun, field, raw_id, 1, @max_id, "camara.R2"),
         {:ok, reply} <- Http.get(client, "#{prefix}#{id}") do
      read_one(fun, reply, reader)
    end
  end

  defp read_one(_fun, %{status: 404}, _reader), do: {:ok, nil}

  defp read_one(fun, reply, reader) do
    Http.shaped(fun, fn -> reader.(fun, dados(fun, Http.json(reply.text, true))) end)
  end

  defp check_page(fun, value) when is_integer(value) do
    check_int(fun, "page", value, 1, @max_id, "camara.R3")
  end

  defp check_page(fun, _value) do
    {:error, Error.bad_input(fun, "page", "camara.R3", "#{fun}: page must be an integer")}
  end

  defp check_int(fun, field, value, lo, hi, rule) do
    if is_integer(value) and value >= lo and value <= hi do
      {:ok, value}
    else
      {:error, Error.bad_argument(fun, field, rule, "#{fun}: #{field} out of range")}
    end
  end

  defp bill_type_of(fun, value) do
    cond do
      Text.over_cap?(value) ->
        {:error,
         Error.bad_argument(fun, "billType", "camara.R3", "#{fun}: billType over 256 chars")}

      not is_binary(value) or not String.valid?(value) ->
        {:error,
         Error.bad_input(fun, "billType", "camara.R3", "#{fun}: billType is not valid text")}

      true ->
        code =
          value
          |> Text.trim()
          |> ascii_upper()

        if bill_type_code?(code) do
          {:ok, code}
        else
          {:error,
           Error.bad_argument(
             fun,
             "billType",
             "camara.R3",
             "#{fun}: billType must be 1 to 10 ASCII letters"
           )}
        end
    end
  end

  defp bill_type_code?(code) do
    len = byte_size(code)
    len >= 1 and len <= 10 and all_upper?(code)
  end

  defp all_upper?(<<>>), do: true
  defp all_upper?(<<c, rest::binary>>) when c in ?A..?Z, do: all_upper?(rest)
  defp all_upper?(_other), do: false

  defp ascii_upper(text) do
    for <<c <- text>>, into: <<>> do
      if c >= ?a and c <= ?z, do: <<c - 32>>, else: <<c>>
    end
  end

  defp dados(fun, body) do
    case Shape.object(fun, body) do
      %{"dados" => val} -> val
      _other -> raise Shape.mismatch(fun)
    end
  end
end
