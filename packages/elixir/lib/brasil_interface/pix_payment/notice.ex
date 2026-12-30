# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.PixPayment.Notice do
  @moduledoc false
  # The readers of the notifications of received Pix (pixPayment.R5 to R8). Fields are read in the order of the JSON,
  # and the first wrong one is the error.

  alias BrasilInterface.Error
  alias BrasilInterface.PixBody

  @spec payments(term()) :: {:ok, [map()]} | {:error, Error.t()}
  def payments(body) do
    read = PixBody.new("pixPayment.getPayments", "pixPayment.R5")

    with {:ok, node} <- PixBody.parse(read, body),
         {:ok, items} <- PixBody.list(read, node, "pix", "pixPayment.R6") do
      PixBody.each(items, &payment(read, &1))
    end
  end

  defp payment(read, pix) do
    with {:ok, end_to_end_id} <- PixBody.text(read, pix, "endToEndId"),
         {:ok, amount} <- PixBody.amount(read, pix, "valor"),
         {:ok, paid_at} <- PixBody.text(read, pix, "horario"),
         {:ok, txid} <- PixBody.optional(read, pix, "txid"),
         {:ok, receiver} <- PixBody.optional(read, pix, "chave"),
         {:ok, message} <- PixBody.optional(read, pix, "infoPagador") do
      {:ok,
       %{
         end_to_end_id: end_to_end_id,
         amount: amount,
         paid_at: paid_at,
         txid: txid,
         receiver: receiver,
         message: message
       }}
    end
  end

  @spec refunds(term()) :: {:ok, [map()]} | {:error, Error.t()}
  def refunds(body) do
    read = PixBody.new("pixPayment.getRefunds", "pixPayment.R5")

    with {:ok, node} <- PixBody.parse(read, body),
         {:ok, items} <- PixBody.list(read, node, "pix", "pixPayment.R7"),
         {:ok, groups} <- PixBody.each(items, &refunds_of(read, &1)) do
      {:ok, Enum.concat(groups)}
    end
  end

  defp refunds_of(read, pix) do
    with {:ok, end_to_end_id} <- PixBody.text(read, pix, "endToEndId"),
         {:ok, items} <- PixBody.optional_list(read, pix, "devolucoes") do
      PixBody.each(items || [], &refund(read, end_to_end_id, &1))
    end
  end

  defp refund(read, end_to_end_id, refund) do
    with {:ok, times} <- PixBody.object(read, Map.get(refund, "horario"), "horario"),
         {:ok, fields} <- refund_fields(read, refund),
         {:ok, requested_at} <- PixBody.optional(read, times, "solicitacao"),
         {:ok, settled_at} <- PixBody.optional(read, times, "liquidacao"),
         {:ok, reason} <- PixBody.optional(read, refund, "motivo") do
      {:ok,
       Map.merge(fields, %{
         end_to_end_id: end_to_end_id,
         requested_at: requested_at,
         settled_at: settled_at,
         reason: reason
       })}
    end
  end

  # The id, the return id, the amount, the status and the nature of a refund (R7).
  defp refund_fields(read, refund) do
    with {:ok, refund_id} <- PixBody.text(read, refund, "id"),
         {:ok, return_id} <- PixBody.text(read, refund, "rtrId"),
         {:ok, amount} <- PixBody.amount(read, refund, "valor"),
         {:ok, status} <- PixBody.text(read, refund, "status"),
         {:ok, nature} <- PixBody.optional(read, refund, "natureza") do
      {:ok,
       %{
         refund_id: refund_id,
         return_id: return_id,
         amount: amount,
         status: status,
         nature: nature || "ORIGINAL"
       }}
    end
  end

  @spec charges(term()) :: {:ok, [map()]} | {:error, Error.t()}
  def charges(body) do
    read = PixBody.new("pixPayment.getCharges", "pixPayment.R5")

    with {:ok, node} <- PixBody.parse(read, body),
         {:ok, groups} <- charge_groups(read, node),
         {:ok, lists} <-
           PixBody.each(groups, fn {type, items} -> charges_of(read, type, items) end) do
      {:ok, Enum.concat(lists)}
    end
  end

  # The immediate charges, then the ones with a due date. A notification has at least one of the lists (R8).
  defp charge_groups(read, node) do
    with {:ok, immediate} <- PixBody.optional_list(read, node, "cobs", "pixPayment.R8"),
         {:ok, due} <- PixBody.optional_list(read, node, "cobsv", "pixPayment.R8") do
      if immediate == nil and due == nil,
        do: {:error, PixBody.bad(read, "cobs", "pixPayment.R8")},
        else: {:ok, [{"immediate", immediate || []}, {"due", due || []}]}
    end
  end

  defp charges_of(read, type, items) do
    PixBody.each(items, fn charge ->
      with {:ok, txid} <- PixBody.text(read, charge, "txid"),
           {:ok, status} <- PixBody.text(read, charge, "status"),
           {:ok, value} <- PixBody.child(read, charge, "valor"),
           {:ok, amount} <- PixBody.optional_amount(read, value, "original"),
           {:ok, pix_code} <- PixBody.optional(read, charge, "pixCopiaECola") do
        {:ok, %{type: type, txid: txid, status: status, amount: amount, pix_code: pix_code}}
      end
    end)
  end
end
