# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.ReceivedInvoice do
  @moduledoc """
  The invoices (NF-e) and events that the tax authority keeps for a company, from `NFeDistribuicaoDFe`
  (`receivedInvoice.R1` to `R10`). It needs the company's own ICP-Brasil certificate.

  The options are `timeout`, for the whole request, and `user_agent`. For a fake server only, `base_url` is
  `https://127.0.0.1:<port>/`, and `server_ca_pem` the only root trusted for it. Nothing is retried.
  """

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.ReceivedInvoice.Client
  alias BrasilInterface.ReceivedInvoice.Document
  alias BrasilInterface.ReceivedInvoice.GetByKeyRequest
  alias BrasilInterface.ReceivedInvoice.GetByNsuRequest
  alias BrasilInterface.ReceivedInvoice.ListSinceRequest
  alias BrasilInterface.ReceivedInvoice.Page
  alias BrasilInterface.ReceivedInvoice.Query
  alias BrasilInterface.ReceivedInvoice.Reply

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

    with {:ok, client} <- Client.new(fun, opts),
         :ok <- of_type(fun, request, ListSinceRequest),
         {:ok, _asked, reply} <- Query.ask(client, request, "afterNsu", after_nsu(request)) do
      Reply.page(fun, reply)
    end
  end

  defp after_nsu(%{after_nsu: nil}), do: "0"
  defp after_nsu(request), do: request.after_nsu

  @doc """
  The document of one NSU, or nil when there is none.

  The service allows 20 calls an hour: count the ones of `get_by_nsu/2` and `get_by_key/2` together
  (`receivedInvoice.R7`).
  """
  @spec get_by_nsu(GetByNsuRequest.t(), [option()]) ::
          {:ok, Document.t() | nil} | {:error, Error.t()}
  def get_by_nsu(request, opts \\ []) do
    fun = "receivedInvoice.getByNsu"

    with {:ok, client} <- Client.new(fun, opts),
         :ok <- of_type(fun, request, GetByNsuRequest),
         {:ok, asked, reply} <- Query.ask(client, request, "nsu", request.nsu) do
      Reply.document(fun, "nsu", asked, reply)
    end
  end

  @doc """
  The invoice of one key, or nil when there is none.

  The service allows 20 calls an hour: count the ones of `get_by_nsu/2` and `get_by_key/2` together
  (`receivedInvoice.R7`).
  """
  @spec get_by_key(GetByKeyRequest.t(), [option()]) ::
          {:ok, Document.t() | nil} | {:error, Error.t()}
  def get_by_key(request, opts \\ []) do
    fun = "receivedInvoice.getByKey"

    with {:ok, client} <- Client.new(fun, opts),
         :ok <- of_type(fun, request, GetByKeyRequest),
         {:ok, asked, reply} <- Query.ask(client, request, "key", request.key) do
      Reply.document(fun, "key", asked, reply)
    end
  end

  defp of_type(_fun, %module{}, module), do: :ok

  defp of_type(fun, _other, module) do
    message = "#{fun}: request must be a #{inspect(module)}"
    {:error, Error.bad_argument(fun, "request", "receivedInvoice.R3", message)}
  end
end
