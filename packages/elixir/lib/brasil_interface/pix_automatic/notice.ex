# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.PixAutomatic.Notice do
  @moduledoc false
  # The readers of the notifications of recurrences and of their charges (pixAutomatic.R14 to R16). Fields are read in
  # the order of the JSON, and the first wrong one is the error.

  alias BrasilInterface.Error
  alias BrasilInterface.PixBody

  @spec recurrences(term()) :: {:ok, [map()]} | {:error, Error.t()}
  def recurrences(body) do
    read = PixBody.new("pixAutomatic.getRecurrences", "pixAutomatic.R14")

    with {:ok, node} <- PixBody.parse(read, body),
         {:ok, items} <- PixBody.list(read, node, "recs", "pixAutomatic.R15") do
      PixBody.each(items, &notice(read, &1))
    end
  end

  @spec charges(term()) :: {:ok, [map()]} | {:error, Error.t()}
  def charges(body) do
    read = PixBody.new("pixAutomatic.getCharges", "pixAutomatic.R14")

    with {:ok, node} <- PixBody.parse(read, body),
         {:ok, items} <- PixBody.list(read, node, "cobsr", "pixAutomatic.R16") do
      PixBody.each(items, &charge(read, &1))
    end
  end

  defp charge(read, item) do
    with {:ok, base} <- notice(read, item),
         {:ok, txid} <- PixBody.text(read, item, "txid"),
         {:ok, value} <- PixBody.child(read, item, "valor"),
         {:ok, amount} <- PixBody.optional_amount(read, value, "original") do
      {:ok, Map.merge(base, %{txid: txid, amount: amount})}
    end
  end

  # The fields that both notices have (R14). The reason comes from the rejection when it is there and not empty, else
  # from the cancellation.
  defp notice(read, node) do
    with {:ok, ended} <- PixBody.child(read, node, "encerramento"),
         {:ok, rejection} <- PixBody.child(read, ended, "rejeicao"),
         {:ok, why} <- reason(read, ended, rejection),
         {:ok, identity} <- identity(read, node),
         {:ok, code} <- PixBody.optional(read, why, "codigo"),
         {:ok, description} <- PixBody.optional(read, why, "descricao") do
      {:ok, Map.merge(identity, %{reason_code: code, reason: description})}
    end
  end

  defp identity(read, node) do
    with {:ok, recurrence_id} <- PixBody.text(read, node, "idRec"),
         {:ok, status} <- PixBody.text(read, node, "status") do
      {:ok, %{recurrence_id: recurrence_id, status: status}}
    end
  end

  defp reason(_read, _ended, rejection) when map_size(rejection) > 0, do: {:ok, rejection}
  defp reason(read, ended, _rejection), do: PixBody.child(read, ended, "cancelamento")
end
