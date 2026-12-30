# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.PixPayment do
  @moduledoc """
  The Pix payments of the Pix API: the body that asks for a refund (pixPayment.R1 to R4), and the notifications the PSP
  sends to your webhook when a Pix arrives, when a refund ends or when a charge changes (pixPayment.R5 to R8). The
  library receives and sends nothing: the server and the HTTP client are yours.

  A refund is requested with `PUT /pix/{e2eid}/devolucao/{id}`, with an `id` of yours. Amounts are text such as
  `"110.00"`, and the keys of the returned maps are snake_case.
  """

  alias BrasilInterface.Error
  alias BrasilInterface.PixFields
  alias BrasilInterface.PixPayment.Notice

  @shape "pixPayment.R1"

  defmodule RefundInput do
    @moduledoc "The fields of a refund (pixPayment.buildRefund), all text (pixPayment.R1)."
    defstruct [:amount, :nature, :description]

    @type t :: %__MODULE__{
            amount: String.t() | nil,
            nature: String.t() | nil,
            description: String.t() | nil
          }
  end

  @typedoc "A received Pix."
  @type payment :: %{
          end_to_end_id: String.t(),
          amount: String.t(),
          paid_at: String.t(),
          txid: String.t() | nil,
          receiver: String.t() | nil,
          message: String.t() | nil
        }

  @typedoc "A refund of a received Pix. `status` and `nature` come as the PSP writes them."
  @type refund :: %{
          end_to_end_id: String.t(),
          refund_id: String.t(),
          return_id: String.t(),
          amount: String.t(),
          status: String.t(),
          nature: String.t(),
          requested_at: String.t() | nil,
          settled_at: String.t() | nil,
          reason: String.t() | nil
        }

  @typedoc "A charge that changed. `type` is `immediate` or `due`."
  @type charge :: %{
          type: String.t(),
          txid: String.t(),
          status: String.t(),
          amount: String.t() | nil,
          pix_code: String.t() | nil
        }

  @doc """
  The JSON body that asks for a refund, for `PUT /pix/{e2eid}/devolucao/{id}` of the Pix API (pixPayment.R1). It sends
  nothing. Errors are `invalid_argument` for the first field that is wrong, in the order of the record.
  """
  @spec build_refund(term()) :: {:ok, String.t()} | {:error, Error.t()}
  def build_refund(%RefundInput{} = fields) do
    function = "pixPayment.buildRefund"

    with {:ok, amount} <- PixFields.required(function, "amount", @shape, fields.amount),
         {:ok, cents} <- PixFields.hundredths(function, "amount", "pixPayment.R2", amount),
         {:ok, nature} <- PixFields.optional(function, "nature", @shape, fields.nature),
         {:ok, nature} <- nature_member(function, nature),
         {:ok, description} <-
           PixFields.optional(function, "description", @shape, fields.description),
         {:ok, description} <- description_member(function, description) do
      {:ok, ~s({"valor":#{PixFields.money(cents)}#{nature}#{description}})}
    end
  end

  def build_refund(_other),
    do: {:error, PixFields.not_a_record("pixPayment.buildRefund", @shape)}

  @doc "Like `build_refund/1`, raising on error."
  @spec build_refund!(term()) :: String.t()
  def build_refund!(fields) do
    fields
    |> build_refund()
    |> Error.unwrap!()
  end

  @doc """
  The payments of a notification, in order (pixPayment.R6). A notification does not prove the payment: confirm the
  sender, or ask the PSP for it before you deliver. Errors are `invalid_input` for a body that is not the JSON of a Pix
  notification.
  """
  @spec get_payments(term()) :: {:ok, [payment()]} | {:error, Error.t()}
  def get_payments(body), do: Notice.payments(body)

  @doc "Like `get_payments/1`, raising on error."
  @spec get_payments!(term()) :: [payment()]
  def get_payments!(body) do
    body
    |> get_payments()
    |> Error.unwrap!()
  end

  @doc """
  The refunds of every payment of a notification, in order (pixPayment.R7). The same Pix can come more than once, so
  count it by `end_to_end_id`. The errors are those of `get_payments/1`.
  """
  @spec get_refunds(term()) :: {:ok, [refund()]} | {:error, Error.t()}
  def get_refunds(body), do: Notice.refunds(body)

  @doc "Like `get_refunds/1`, raising on error."
  @spec get_refunds!(term()) :: [refund()]
  def get_refunds!(body) do
    body
    |> get_refunds()
    |> Error.unwrap!()
  end

  @doc """
  The charges of a charge notification: the immediate ones, then the ones with a due date (pixPayment.R8). The errors are
  those of `get_payments/1`.
  """
  @spec get_charges(term()) :: {:ok, [charge()]} | {:error, Error.t()}
  def get_charges(body), do: Notice.charges(body)

  @doc "Like `get_charges/1`, raising on error."
  @spec get_charges!(term()) :: [charge()]
  def get_charges!(body) do
    body
    |> get_charges()
    |> Error.unwrap!()
  end

  # The nature, when it is given: ORIGINAL for a common Pix or a purchase with change, RETIRADA for a withdrawal (R3).
  defp nature_member(_function, nil), do: {:ok, ""}

  defp nature_member(_function, nature) when nature in ["ORIGINAL", "RETIRADA"],
    do: {:ok, ~s(,"natureza":"#{nature}")}

  defp nature_member(function, _nature),
    do: {:error, PixFields.bad(function, "nature", "pixPayment.R3")}

  # The description shown to the payer, 1 to 140 characters, when it is given (R4).
  defp description_member(_function, nil), do: {:ok, ""}

  defp description_member(function, text) do
    with {:ok, quoted} <- PixFields.text(function, "description", "pixPayment.R4", 140, text),
         do: {:ok, ~s(,"descricao":#{quoted})}
  end
end
