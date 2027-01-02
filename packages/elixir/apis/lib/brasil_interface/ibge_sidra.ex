# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.IbgeSidra do
  @moduledoc """
  IBGE SIDRA aggregate tables client (`ibgeSidra.R1` to `R8`).
  No API key. The live API enforces a limit of 100,000 values per request.
  """

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Apis.Http
  alias BrasilInterface.IbgeSidra.Parser
  alias BrasilInterface.IbgeSidra.Path
  alias BrasilInterface.IbgeSidra.SidraValue

  @fun "ibgeSidra.query"
  @base_url "https://apisidra.ibge.gov.br"

  @doc "Queries an IBGE SIDRA aggregate table (`ibgeSidra.R1` to `R8`)."
  @spec query(term(), [BrasilInterface.Apis.option()] | nil) ::
          {:ok, [SidraValue.t()]} | {:error, Error.t()}
  def query(q, opts \\ []) do
    with {:ok, client} <- Http.client(@fun, @base_url, opts),
         {:ok, path} <- Path.build(q),
         {:ok, body} <-
           Http.get_json(client, path, {"query", "ibgeSidra.R6"}, false, "ibgeSidra.R6") do
      Http.shaped(@fun, fn -> Parser.parse_body(body) end)
    end
  end

  @doc "Like `query/2`, raising on error."
  @spec query!(term(), [BrasilInterface.Apis.option()] | nil) :: [SidraValue.t()]
  def query!(q, opts \\ []) do
    q
    |> query(opts)
    |> Error.unwrap!()
  end
end
