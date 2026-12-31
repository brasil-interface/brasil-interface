# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Aneel.DatasetSearchQuery do
  @moduledoc "Search input record for `BrasilInterface.Aneel.search_datasets/2` (aneel.R4)."

  defstruct [:query, page: nil]

  @type t :: %__MODULE__{
          query: String.t(),
          page: integer() | nil
        }
end
