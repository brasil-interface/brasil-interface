# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Bndes.DatasetSearchQuery do
  @moduledoc "Search parameters for BNDES CKAN datasets (bndes.R1)."
  @type t :: %__MODULE__{query: term(), page: term()}
  defstruct query: nil, page: nil
end

defmodule BrasilInterface.Bndes.DatasetSummary do
  @moduledoc "One dataset summary returned by `search_datasets/2` (bndes.R4)."
  @type t :: %__MODULE__{
          id: String.t(),
          name: String.t(),
          title: String.t(),
          notes: String.t() | nil,
          link: String.t() | nil,
          organization: String.t() | nil,
          modified_at: String.t() | nil,
          resource_count: non_neg_integer()
        }
  defstruct [
    :id,
    :name,
    :title,
    :notes,
    :link,
    :organization,
    :modified_at,
    :resource_count
  ]
end

defmodule BrasilInterface.Bndes.DatasetPage do
  @moduledoc "One page of dataset search results (bndes.R4)."
  @type t :: %__MODULE__{items: [BrasilInterface.Bndes.DatasetSummary.t()], has_more: boolean()}
  defstruct [:items, :has_more]
end

defmodule BrasilInterface.Bndes.DatasetResource do
  @moduledoc "One resource inside a BNDES dataset (bndes.R5)."
  @type t :: %__MODULE__{
          id: String.t(),
          name: String.t(),
          format: String.t(),
          resource_link: String.t() | nil,
          description: String.t() | nil,
          size: non_neg_integer() | nil,
          last_modified: String.t() | nil
        }
  defstruct [:id, :name, :format, :resource_link, :description, :size, :last_modified]
end

defmodule BrasilInterface.Bndes.Dataset do
  @moduledoc "Full dataset metadata returned by `get_dataset/2` (bndes.R5)."
  @type t :: %__MODULE__{
          id: String.t(),
          name: String.t(),
          title: String.t(),
          notes: String.t() | nil,
          link: String.t() | nil,
          organization: String.t() | nil,
          license_title: String.t() | nil,
          modified_at: String.t() | nil,
          tags: [String.t()],
          resources: [BrasilInterface.Bndes.DatasetResource.t()]
        }
  defstruct [
    :id,
    :name,
    :title,
    :notes,
    :link,
    :organization,
    :license_title,
    :modified_at,
    :tags,
    :resources
  ]
end
