# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.BcbRates.HomeLoanRate do
  @moduledoc "One monthly home-loan average rate row (`tipoModalidade = 'M'`, not a credit offer)."

  alias BrasilInterface.Apis.Shape

  @enforce_keys [
    :year_month,
    :month_label,
    :modality,
    :position,
    :institution,
    :cnpj8,
    :rate_per_month,
    :rate_per_year
  ]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          year_month: String.t(),
          month_label: String.t(),
          modality: String.t(),
          position: non_neg_integer(),
          institution: String.t(),
          cnpj8: String.t(),
          rate_per_month: String.t(),
          rate_per_year: String.t()
        }

  @doc false
  @spec read(String.t(), term()) :: t()
  def read(fun, raw) do
    row = Shape.object(fun, raw)

    %__MODULE__{
      year_month: Shape.text(fun, row, "anoMes"),
      month_label: Shape.text(fun, row, "Mes"),
      modality: Shape.text(fun, row, "Modalidade"),
      position: whole(fun, row, "Posicao"),
      institution: Shape.text(fun, row, "InstituicaoFinanceira"),
      cnpj8: Shape.text(fun, row, "cnpj8"),
      rate_per_month: Shape.decimal(fun, row, "TaxaJurosAoMes"),
      rate_per_year: Shape.decimal(fun, row, "TaxaJurosAoAno")
    }
  end

  defp whole(fun, raw, key) do
    text = Shape.decimal(fun, raw, key)

    if Regex.match?(~r/\A[0-9]+\z/, text) and String.to_integer(text) <= 9_007_199_254_740_991,
      do: String.to_integer(text),
      else: raise(Shape.mismatch(fun))
  end
end
