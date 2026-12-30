# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.NfeCheck do
  @moduledoc """
  Pre-send NF-e field checker over already-read fields (nfeCheck.R1 to nfeCheck.R4).
  """

  alias BrasilInterface.Cfop
  alias BrasilInterface.Cnpj
  alias BrasilInterface.Cpf
  alias BrasilInterface.Csosn
  alias BrasilInterface.Cst
  alias BrasilInterface.Error
  alias BrasilInterface.Ncm
  alias BrasilInterface.NfeKey

  @doc "Computes the expected NF-e total (`vNF`, MOC 7.0 Anexo I W16-10) in cents (nfeCheck.R1, nfeCheck.R2)."
  @spec expected_total(term(), term(), term(), term()) :: {:ok, integer()} | {:error, Error.t()}
  def expected_total(products_total_cents, discount_cents, icms_deson_cents, additions_cents) do
    if Enum.all?(
         [products_total_cents, discount_cents, icms_deson_cents, additions_cents],
         &non_negative_int?/1
       ) do
      {:ok, products_total_cents - discount_cents - icms_deson_cents + additions_cents}
    else
      {:error,
       Error.new(
         :invalid_input,
         "nfeCheck.expectedTotal",
         "nfeCheck.expectedTotal: all monetary amounts must be non-negative integers in cents",
         "nfeCheck.R1"
       )}
    end
  end

  @doc "Like `expected_total/4`, raising on error."
  @spec expected_total!(term(), term(), term(), term()) :: integer()
  def expected_total!(products_total_cents, discount_cents, icms_deson_cents, additions_cents) do
    products_total_cents
    |> expected_total(discount_cents, icms_deson_cents, additions_cents)
    |> Error.unwrap!()
  end

  @doc "Checks access key, issuer/recipient documents, and MOC 7.0 W16-10 total over already-read NF-e fields (nfeCheck.R3)."
  @spec check(String.t(), String.t(), String.t(), term(), term(), term(), term(), term()) :: [
          String.t()
        ]
  def check(
        access_key,
        issuer_cnpj,
        recipient_document,
        products_total_cents,
        discount_cents,
        icms_deson_cents,
        additions_cents,
        invoice_total_cents
      ) do
    key_valid = NfeKey.valid?(access_key)
    issuer_valid = Cnpj.valid?(issuer_cnpj)

    []
    |> add_if(not key_valid, "invalid_access_key")
    |> add_if(not issuer_valid, "invalid_issuer_cnpj")
    |> add_if(
      key_valid and issuer_valid and
        NfeKey.get_info!(access_key).issuer != Cnpj.parse!(issuer_cnpj),
      "issuer_key_mismatch"
    )
    |> add_if(invalid_recipient?(recipient_document), "invalid_recipient_document")
    |> check_amounts(
      products_total_cents,
      discount_cents,
      icms_deson_cents,
      additions_cents,
      invoice_total_cents
    )
    |> Enum.reverse()
  end

  @doc "Checks NCM, CFOP, CST/CSOSN, and item total (`quantity * unit_price_cents == item_total_cents`) of one NF-e item (nfeCheck.R4)."
  @spec check_item(String.t(), String.t(), String.t(), term(), term(), term()) :: [String.t()]
  def check_item(ncm_code, cfop_code, tax_situation, quantity, unit_price_cents, item_total_cents) do
    []
    |> add_if(not Ncm.valid?(ncm_code), "invalid_ncm")
    |> add_if(not Cfop.valid?(cfop_code), "invalid_cfop")
    |> add_if(
      not Cst.valid?(tax_situation) and not Csosn.valid?(tax_situation),
      "invalid_tax_situation"
    )
    |> check_item_amounts(quantity, unit_price_cents, item_total_cents)
    |> Enum.reverse()
  end

  defp non_negative_int?(value), do: is_integer(value) and value >= 0

  defp add_if(issues, true, code), do: [code | issues]
  defp add_if(issues, false, _code), do: issues

  defp invalid_recipient?(doc) when is_binary(doc) do
    String.trim(doc) != "" and not Cpf.valid?(doc) and not Cnpj.valid?(doc)
  end

  defp invalid_recipient?(_doc), do: false

  defp check_amounts(issues, products, discount, icms_deson, additions, invoice_total) do
    if Enum.all?([products, discount, icms_deson, additions, invoice_total], &non_negative_int?/1) do
      expected = products - discount - icms_deson + additions
      add_if(issues, invoice_total != expected, "total_mismatch")
    else
      ["negative_amount" | issues]
    end
  end

  defp check_item_amounts(issues, quantity, unit_price, item_total) do
    if Enum.all?([quantity, unit_price, item_total], &non_negative_int?/1) do
      add_if(issues, quantity * unit_price != item_total, "item_total_mismatch")
    else
      ["negative_amount" | issues]
    end
  end
end
