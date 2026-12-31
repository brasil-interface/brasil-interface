# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Transferegov.ActionPlan do
  @moduledoc "One special transfer action plan without bank, branch or account fields (DEC-665)."

  alias BrasilInterface.Apis.Shape

  defstruct [
    :id,
    :code,
    :year,
    :modality,
    :status,
    :beneficiary_cnpj,
    :beneficiary_name,
    :beneficiary_uf,
    :parliamentarian_name,
    :amendment_year,
    :parliamentarian_code,
    :amendment_sequence,
    :amendment_number,
    :amendment_formatted_code,
    :policy_areas,
    :budget_description,
    :impediment_reason,
    :current_expense_amount,
    :investment_amount,
    :program_id
  ]

  @type t :: %__MODULE__{
          id: integer(),
          code: String.t(),
          year: integer(),
          modality: String.t(),
          status: String.t(),
          beneficiary_cnpj: String.t(),
          beneficiary_name: String.t(),
          beneficiary_uf: String.t(),
          parliamentarian_name: String.t(),
          amendment_year: String.t(),
          parliamentarian_code: String.t(),
          amendment_sequence: integer(),
          amendment_number: String.t(),
          amendment_formatted_code: String.t(),
          policy_areas: String.t() | nil,
          budget_description: String.t() | nil,
          impediment_reason: String.t() | nil,
          current_expense_amount: String.t(),
          investment_amount: String.t(),
          program_id: integer()
        }

  @spec read(String.t(), map()) :: t()
  def read(fun, raw) do
    map = Shape.object(fun, raw)

    %__MODULE__{
      id: whole(fun, map, "id_plano_acao"),
      code: Shape.text(fun, map, "codigo_plano_acao"),
      year: whole(fun, map, "ano_plano_acao"),
      modality: Shape.text(fun, map, "modalidade_plano_acao"),
      status: Shape.text(fun, map, "situacao_plano_acao"),
      beneficiary_cnpj: Shape.text(fun, map, "cnpj_beneficiario_plano_acao"),
      beneficiary_name: Shape.text(fun, map, "nome_beneficiario_plano_acao"),
      beneficiary_uf: Shape.text(fun, map, "uf_beneficiario_plano_acao"),
      parliamentarian_name: Shape.text(fun, map, "nome_parlamentar_emenda_plano_acao"),
      amendment_year: Shape.text(fun, map, "ano_emenda_parlamentar_plano_acao"),
      parliamentarian_code: Shape.text(fun, map, "codigo_parlamentar_emenda_plano_acao"),
      amendment_sequence: whole(fun, map, "sequencial_emenda_parlamentar_plano_acao"),
      amendment_number: Shape.text(fun, map, "numero_emenda_parlamentar_plano_acao"),
      amendment_formatted_code:
        Shape.text(fun, map, "codigo_emenda_parlamentar_formatado_plano_acao"),
      policy_areas:
        Shape.optional_text(fun, map, "codigo_descricao_areas_politicas_publicas_plano_acao"),
      budget_description:
        Shape.optional_text(fun, map, "descricao_programacao_orcamentaria_plano_acao"),
      impediment_reason: Shape.optional_text(fun, map, "motivo_impedimento_plano_acao"),
      current_expense_amount: Shape.decimal(fun, map, "valor_custeio_plano_acao"),
      investment_amount: Shape.decimal(fun, map, "valor_investimento_plano_acao"),
      program_id: whole(fun, map, "id_programa")
    }
  end

  defp whole(fun, raw, key) do
    text = Shape.decimal(fun, raw, key)

    if Regex.match?(~r/\A[0-9]+\z/, text) and String.to_integer(text) <= 9_007_199_254_740_991,
      do: String.to_integer(text),
      else: raise(Shape.mismatch(fun))
  end
end
