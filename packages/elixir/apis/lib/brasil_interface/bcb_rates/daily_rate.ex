# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.BcbRates.DailyRate do
  @moduledoc "One daily average interest rate row (`tipoModalidade = 'D'`, not a credit offer)."

  alias BrasilInterface.Apis.Shape

  @enforce_keys [
    :start_date,
    :end_date,
    :segment,
    :modality,
    :position,
    :institution,
    :cnpj8,
    :rate_per_month,
    :rate_per_year
  ]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          start_date: String.t(),
          end_date: String.t(),
          segment: String.t(),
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
      start_date: Shape.text(fun, row, "InicioPeriodo"),
      end_date: Shape.text(fun, row, "FimPeriodo"),
      segment: Shape.text(fun, row, "Segmento"),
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
