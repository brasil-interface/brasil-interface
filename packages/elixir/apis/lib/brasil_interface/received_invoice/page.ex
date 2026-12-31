# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.ReceivedInvoice.Page do
  @moduledoc """
  The answer of `BrasilInterface.ReceivedInvoice.list_since/2` (`receivedInvoice.R7`): at most 50 `documents`, in
  the order sent. Keep `last_nsu`, and send it as the next `after_nsu`. `max_nsu` is the last NSU that the service
  has. When `has_more` is false, wait one hour before the next call: an earlier one blocks the CNPJ.
  """

  alias BrasilInterface.ReceivedInvoice.Document

  defstruct [:documents, :last_nsu, :max_nsu, :has_more]

  @type t :: %__MODULE__{
          documents: [Document.t()],
          last_nsu: String.t(),
          max_nsu: String.t(),
          has_more: boolean()
        }
end
