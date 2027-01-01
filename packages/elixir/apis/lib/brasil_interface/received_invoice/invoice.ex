# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.ReceivedInvoice.Invoice do
  @moduledoc """
  The main fields of an invoice, as sent (`receivedInvoice.R9`). `total` is text, e.g. `"1234.50"`. `status` is nil
  when the document does not say one of the three.
  """

  defstruct [:issuer_tax_id, :issuer_name, :issued_at, :total, :status]

  @type t :: %__MODULE__{
          issuer_tax_id: String.t(),
          issuer_name: String.t(),
          issued_at: String.t(),
          total: String.t(),
          status: :authorized | :denied | :cancelled | nil
        }
end
