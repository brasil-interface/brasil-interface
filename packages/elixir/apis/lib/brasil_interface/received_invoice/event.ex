# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.ReceivedInvoice.Event do
  @moduledoc """
  The main fields of an event, as sent (`receivedInvoice.R9`). `code` is its type, e.g. `"110111"`, and `protocol`
  is the one of the event itself.
  """

  defstruct [:code, :sequence, :description, :occurred_at, :protocol]

  @type t :: %__MODULE__{
          code: String.t(),
          sequence: String.t(),
          description: String.t(),
          occurred_at: String.t(),
          protocol: String.t()
        }
end
