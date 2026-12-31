# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Pncp.TenderQuery do
  @moduledoc "Query parameters for `BrasilInterface.Pncp.list_tenders/2` (pncp.R2)."
  defstruct [:start_date, :end_date, :modality, :page]

  @type t :: %__MODULE__{
          start_date: term(),
          end_date: term(),
          modality: term(),
          page: term()
        }
end

defmodule BrasilInterface.Pncp.Tender do
  @moduledoc "Public procurement notice summary returned by PNCP (pncp.R4)."
  @enforce_keys [
    :control_number,
    :purchase_number,
    :year,
    :process,
    :organ_cnpj,
    :organ_name,
    :unit_name,
    :municipality,
    :uf,
    :modality_id,
    :modality_name,
    :status,
    :description,
    :estimated_total,
    :published_at
  ]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          control_number: String.t(),
          purchase_number: String.t(),
          year: integer(),
          process: String.t() | nil,
          organ_cnpj: String.t(),
          organ_name: String.t(),
          unit_name: String.t(),
          municipality: String.t(),
          uf: String.t(),
          modality_id: integer(),
          modality_name: String.t(),
          status: String.t(),
          description: String.t(),
          estimated_total: String.t() | nil,
          published_at: String.t()
        }
end

defmodule BrasilInterface.Pncp.TenderPage do
  @moduledoc "One page of `BrasilInterface.Pncp.Tender` notices (pncp.R4)."
  @enforce_keys [:items, :has_more]
  defstruct @enforce_keys

  @type t :: %__MODULE__{items: [BrasilInterface.Pncp.Tender.t()], has_more: boolean()}
end

defmodule BrasilInterface.Pncp.Organ do
  @moduledoc "Public government organ metadata returned by PNCP (pncp.R6)."
  @enforce_keys [
    :cnpj,
    :legal_name,
    :trade_name,
    :legal_nature_code,
    :legal_nature,
    :sphere,
    :power,
    :status,
    :active,
    :validated
  ]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          cnpj: String.t(),
          legal_name: String.t(),
          trade_name: String.t() | nil,
          legal_nature_code: String.t() | nil,
          legal_nature: String.t() | nil,
          sphere: String.t() | nil,
          power: String.t() | nil,
          status: String.t() | nil,
          active: boolean(),
          validated: boolean()
        }
end
