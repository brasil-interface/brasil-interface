# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.NfeCheck do
  @moduledoc """
  Pre-send NF-e field checker over already-read fields (nfeCheck.R1 to nfeCheck.R4).
  """

  alias BrasilInterface.Cnpj
  alias BrasilInterface.Cpf
  alias BrasilInterface.Error
  alias BrasilInterface.NfeCheck.Item
  alias BrasilInterface.NfeKey

  defmodule Input do
    @moduledoc "The fields of an already-read NF-e (`nfeCheck.check`)."
    @enforce_keys [
      :access_key,
      :issuer_cnpj,
      :recipient_document,
      :products_total_cents,
      :discount_cents,
      :icms_deson_cents,
      :additions_cents,
      :invoice_total_cents
    ]
    defstruct [
      :access_key,
      :issuer_cnpj,
      :recipient_document,
      :products_total_cents,
      :discount_cents,
      :icms_deson_cents,
      :additions_cents,
      :invoice_total_cents
    ]

    @type t :: %__MODULE__{
            access_key: String.t() | nil,
            issuer_cnpj: String.t() | nil,
            recipient_document: String.t() | nil,
            products_total_cents: term(),
            discount_cents: term(),
            icms_deson_cents: term(),
            additions_cents: term(),
            invoice_total_cents: term()
          }
  end

  defmodule ItemInput do
    @moduledoc "The fields of one NF-e item (`nfeCheck.checkItem`)."
    @enforce_keys [
      :ncm_code,
      :cfop_code,
      :tax_situation,
      :quantity,
      :unit_price,
      :item_total_cents
    ]
    defstruct [
      :ncm_code,
      :cfop_code,
      :tax_situation,
      :quantity,
      :unit_price,
      :item_total_cents
    ]

    @type t :: %__MODULE__{
            ncm_code: String.t() | nil,
            cfop_code: String.t() | nil,
            tax_situation: String.t() | nil,
            quantity: String.t() | nil,
            unit_price: String.t() | nil,
            item_total_cents: term()
          }
  end

  @doc """
  Computes the expected NF-e total (`vNF`, MOC 7.0 Anexo I W16-10) in cents (nfeCheck.R1, nfeCheck.R2).

  Does not apply the three official W16-10 exceptions (direct billing of new vehicles, imports with CFOP 3xxx,
  NT 2013/005 for `vICMSDeson`) or NT 2025.002's `W60` (`vNFTot` with IBS/CBS/IS).
  """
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

  @doc """
  Checks access key, issuer/recipient documents, and MOC 7.0 W16-10 total over already-read NF-e fields (nfeCheck.R3).

  Does not apply the three official W16-10 exceptions (direct billing of new vehicles, imports with CFOP 3xxx,
  NT 2013/005 for `vICMSDeson`) or NT 2025.002's `W60` (`vNFTot` with IBS/CBS/IS).
  """
  @spec check(Input.t()) :: [String.t()]
  def check(%Input{} = fields) do
    key_valid = NfeKey.valid?(fields.access_key)
    issuer_valid = Cnpj.valid?(fields.issuer_cnpj)

    []
    |> add_if(not key_valid, "invalid_access_key")
    |> add_if(not issuer_valid, "invalid_issuer_cnpj")
    |> add_if(
      key_valid and issuer_valid and
        NfeKey.get_info!(fields.access_key).issuer != Cnpj.parse!(fields.issuer_cnpj),
      "issuer_key_mismatch"
    )
    |> add_if(invalid_recipient?(fields.recipient_document), "invalid_recipient_document")
    |> check_amounts(
      fields.products_total_cents,
      fields.discount_cents,
      fields.icms_deson_cents,
      fields.additions_cents,
      fields.invoice_total_cents
    )
    |> Enum.reverse()
  end

  def check(_other), do: bad_record!("nfeCheck.check", "nfeCheck.R3", "NfeCheck.Input")

  @doc "Checks NCM, CFOP, CST/CSOSN, and item total (`qCom * vUnCom` vs `vProd` with R$ 0.01 tolerance per MOC 7.0 I11-10) of one NF-e item (nfeCheck.R4)."
  @spec check_item(ItemInput.t()) :: [String.t()]
  def check_item(%ItemInput{} = fields), do: Item.check(fields)

  def check_item(_other),
    do: bad_record!("nfeCheck.checkItem", "nfeCheck.R4", "NfeCheck.ItemInput")

  @spec bad_record!(String.t(), String.t(), String.t()) :: no_return()
  defp bad_record!(function, rule, type),
    do:
      raise(Error.bad_argument(function, "fields", rule, "#{function}: fields must be a #{type}"))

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
end
