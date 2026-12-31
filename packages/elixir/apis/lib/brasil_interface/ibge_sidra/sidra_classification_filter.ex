# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.IbgeSidra.SidraClassificationFilter do
  @moduledoc "One classification filter passed in `SidraQuery.classifications` (`ibgeSidra.R1`, `R2`)."

  defstruct [:id, :categories]

  @type t :: %__MODULE__{
          id: term(),
          categories: term()
        }
end
