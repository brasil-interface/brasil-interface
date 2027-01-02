# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Senado do
  @moduledoc """
  Senado Federal Open Data API client (senado.R1 to R10). No key.

  `base_url`, `timeout` (milliseconds) and `user_agent` are the client options (C-NET-5).
  """

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Apis.Http
  alias BrasilInterface.Apis.Shape
  alias BrasilInterface.Senado.Matter
  alias BrasilInterface.Senado.Senator

  @base_url "https://legis.senado.leg.br"
  @max_code 9_007_199_254_740_991

  @doc "List senators currently in office (senado.R2, senado.R5)."
  @spec list_senators([BrasilInterface.Apis.option()] | nil) ::
          {:ok, [Senator.t()]} | {:error, Error.t()}
  def list_senators(opts \\ []) do
    fun = "senado.listSenators"

    with {:ok, client} <- Http.client(fun, @base_url, opts),
         {:ok, body} <-
           Http.get_json(
             client,
             "/dadosabertos/senador/lista/atual.json",
             nil,
             false,
             "senado.R8"
           ) do
      Http.shaped(fun, fn ->
        fun
        |> Shape.object(body)
        |> Map.get("ListaParlamentarEmExercicio")
        |> then(&Shape.object(fun, &1))
        |> Map.get("Parlamentares")
        |> then(&Shape.object(fun, &1))
        |> Map.get("Parlamentar")
        |> Shape.list(fun, &Senator.read(fun, &1))
      end)
    end
  end

  @doc "Like `list_senators/1`, raising on error."
  @spec list_senators!([BrasilInterface.Apis.option()] | nil) :: [Senator.t()]
  def list_senators!(opts \\ []) do
    opts
    |> list_senators()
    |> Error.unwrap!()
  end

  @doc "Look up a senator by numeric code; returns `{:ok, nil}` when absent on HTTP 200 (DEC-511)."
  @spec get_senator(term(), [BrasilInterface.Apis.option()] | nil) ::
          {:ok, Senator.t() | nil} | {:error, Error.t()}
  def get_senator(code, opts \\ []) do
    fetch_entity(
      "senado.getSenator",
      "/dadosabertos/senador/",
      "DetalheParlamentar",
      "Parlamentar",
      code,
      opts,
      &Senator.read/2
    )
  end

  @doc "Like `get_senator/2`, raising on error."
  @spec get_senator!(term(), [BrasilInterface.Apis.option()] | nil) :: Senator.t() | nil
  def get_senator!(code, opts \\ []) do
    code
    |> get_senator(opts)
    |> Error.unwrap!()
  end

  @doc "Look up a legislative matter by numeric code; returns `{:ok, nil}` on `[]` and `{:error, upstream}` on >1 row (DEC-511)."
  @spec get_matter(term(), [BrasilInterface.Apis.option()] | nil) ::
          {:ok, Matter.t() | nil} | {:error, Error.t()}
  def get_matter(code, opts \\ []) do
    fun = "senado.getMatter"

    with {:ok, client} <- Http.client(fun, @base_url, opts),
         {:ok, id} <- code_of(fun, code),
         {:ok, body} <-
           Http.get_json(
             client,
             "/dadosabertos/processo?codigoMateria=#{id}",
             nil,
             false,
             "senado.R8"
           ) do
      Http.shaped(fun, fn -> decode_matter(fun, body) end)
    end
  end

  @doc "Like `get_matter/2`, raising on error."
  @spec get_matter!(term(), [BrasilInterface.Apis.option()] | nil) :: Matter.t() | nil
  def get_matter!(code, opts \\ []) do
    code
    |> get_matter(opts)
    |> Error.unwrap!()
  end

  defp fetch_entity(fun, prefix, root_key, entity_key, code, opts, read) do
    with {:ok, client} <- Http.client(fun, @base_url, opts),
         {:ok, id} <- code_of(fun, code),
         {:ok, body} <- Http.get_json(client, "#{prefix}#{id}.json", nil, false, "senado.R8") do
      Http.shaped(fun, fn -> decode_entity(fun, body, root_key, entity_key, read) end)
    end
  end

  defp decode_entity(fun, body, root_key, entity_key, read) do
    det =
      fun
      |> Shape.object(body)
      |> Map.get(root_key)
      |> then(&Shape.object(fun, &1))

    case Map.get(det, entity_key) do
      nil -> nil
      raw -> read.(fun, raw)
    end
  end

  defp decode_matter(_fun, []), do: nil
  defp decode_matter(fun, [row]), do: Matter.read(fun, row)
  defp decode_matter(fun, _other), do: raise(Shape.mismatch(fun))

  defp code_of(_fun, code) when is_integer(code) and code >= 1 and code <= @max_code,
    do: {:ok, code}

  defp code_of(fun, _code) do
    {:error,
     Error.bad_argument(
       fun,
       "code",
       "senado.R1",
       "#{fun}: code must be an integer from 1 to 2^53 - 1"
     )}
  end
end
