# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.PixFields do
  @moduledoc false
  # The fields that the Pix bodies share: text in JSON quotes, amounts in hundredths and the payer's document
  # (pixCharge.R2 to R6). Each builder passes the rule of its own shape, R3 or R1 for a refund.

  alias BrasilInterface.Cnpj
  alias BrasilInterface.Cpf
  alias BrasilInterface.Error

  @money ~r/\A(0|[1-9][0-9]{0,9})(?:\.([0-9]{1,2}))?\z/
  @control ~r/[\x{0}-\x{1F}\x{7F}-\x{9F}]/u

  # The error of a field that is wrong, named by its rule.
  @spec bad(String.t(), String.t(), String.t()) :: Error.t()
  def bad(function, field, rule),
    do: Error.bad_argument(function, field, rule, "#{function}: bad #{field}")

  # The error of a record that is not the struct of the function's type.
  @spec not_a_record(String.t(), String.t()) :: Error.t()
  def not_a_record(function, rule),
    do: Error.bad_argument(function, "fields", rule, "#{function}: fields must be an object")

  # The text of a field, or nil when it is absent. A value that is not text breaks `shape`.
  @spec optional(String.t(), String.t(), String.t(), term()) ::
          {:ok, String.t() | nil} | {:error, Error.t()}
  def optional(function, name, shape, value) do
    cond do
      value == nil -> {:ok, nil}
      is_binary(value) and String.valid?(value) -> {:ok, value}
      true -> {:error, bad(function, name, shape)}
    end
  end

  # The text of a field that must be there.
  @spec required(String.t(), String.t(), String.t(), term()) ::
          {:ok, String.t()} | {:error, Error.t()}
  def required(function, name, shape, value) do
    case optional(function, name, shape, value) do
      {:ok, nil} -> {:error, bad(function, name, shape)}
      result -> result
    end
  end

  # Text of 1 to `max` code points, in JSON quotes. A control character breaks `control`, or `rule` when none is given.
  # The text is not trimmed.
  @spec text(String.t(), String.t(), String.t(), pos_integer(), String.t(), String.t() | nil) ::
          {:ok, String.t()} | {:error, Error.t()}
  def text(function, name, rule, max, text, control \\ nil) do
    count = length(String.codepoints(text))

    cond do
      count < 1 or count > max -> {:error, bad(function, name, rule)}
      Regex.match?(@control, text) -> {:error, bad(function, name, control || rule)}
      true -> {:ok, json_string(text)}
    end
  end

  # Only `"` and `\` are escaped: the text has no control character (pixCharge.R3).
  @spec json_string(String.t()) :: String.t()
  def json_string(text) do
    escaped = String.replace(text, ["\\", "\""], fn char -> "\\" <> char end)
    "\"" <> escaped <> "\""
  end

  # An amount above zero, in hundredths: up to 10 digits, a point and one or two places (pixCharge.R5).
  @spec hundredths(String.t(), String.t(), String.t(), String.t()) ::
          {:ok, pos_integer()} | {:error, Error.t()}
  def hundredths(function, name, rule, text) do
    with [whole | places] <- Regex.run(@money, text, capture: :all_but_first),
         cents = String.to_integer(whole) * 100 + places_cents(places),
         true <- cents > 0 do
      {:ok, cents}
    else
      _other -> {:error, bad(function, name, rule)}
    end
  end

  defp places_cents([]), do: 0

  defp places_cents([places]) do
    places
    |> String.pad_trailing(2, "0")
    |> String.to_integer()
  end

  # Hundredths as a JSON string with two places, such as "37.00".
  @spec money(non_neg_integer()) :: String.t()
  def money(cents) do
    places =
      cents
      |> rem(100)
      |> to_string()
      |> String.pad_leading(2, "0")

    ~s("#{div(cents, 100)}.#{places}")
  end

  # The `cpf` or `cnpj` member of the payer, without the mask. A document that is neither breaks `rule`.
  @spec document(String.t(), String.t(), String.t()) :: {:ok, String.t()} | {:error, Error.t()}
  def document(function, id, rule) do
    cond do
      Cpf.valid?(id) -> {:ok, ~s("cpf":"#{Cpf.parse!(id)}")}
      Cnpj.valid?(id) -> {:ok, ~s("cnpj":"#{Cnpj.parse!(id)}")}
      true -> {:error, bad(function, "payerTaxId", rule)}
    end
  end
end
