# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.PixCharge.Body do
  @moduledoc false
  # The JSON of the two charges, written by hand (pixCharge.R3). Fields are read in the order of their type, and the
  # first wrong one is the error. Only `"` and `\` are escaped: the text has no control character.

  alias BrasilInterface.Cnpj
  alias BrasilInterface.Cpf
  alias BrasilInterface.Error
  alias BrasilInterface.IsoDate
  alias BrasilInterface.Normalise
  alias BrasilInterface.PixKey

  @money ~r/\A(0|[1-9][0-9]{0,9})(?:\.([0-9]{1,2}))?\z/
  @seconds ~r/\A[0-9]{1,10}\z/
  @max_seconds 2_147_483_647
  @days ~r/\A[0-9]{1,4}\z/
  @hundred 10_000

  @spec immediate(map()) :: {:ok, String.t()} | {:error, Error.t()}
  def immediate(fields) do
    function = "pixCharge.buildImmediate"

    with {:ok, receiver} <- receiver(function, fields.receiver),
         {:ok, amount} <- amount(function, fields.amount),
         {:ok, payer} <- optional_payer(function, fields.payer_tax_id, fields.payer_name),
         {:ok, seconds} <- expiration(function, fields.expiration),
         {:ok, closing} <- closing(function, receiver, fields.message) do
      start =
        ~s({"calendario":{"expiracao":#{seconds}}#{payer},"valor":{"original":#{money(amount)}})

      {:ok, start <> closing}
    end
  end

  @spec due(map()) :: {:ok, String.t()} | {:error, Error.t()}
  def due(fields) do
    function = "pixCharge.buildDue"

    with {:ok, {receiver, amount, due, payer, days}} <- due_head(function, fields),
         {:ok, {charges, discount, until, closing}} <-
           due_tail(function, fields, receiver, amount, due) do
      {:ok, calendar(due, days, payer) <> valor(amount, charges, discount, until) <> closing}
    end
  end

  # The charges, the discount and the closing members of a charge with a due date (R9, R12 to R15).
  defp due_tail(function, fields, receiver, amount, due) do
    with {:ok, charges} <- charges(function, fields, amount),
         {:ok, {discount, until}} <- discount_of(function, fields, amount, due),
         {:ok, closing} <- closing(function, receiver, fields.message) do
      {:ok, {charges, discount, until, closing}}
    end
  end

  # The receiver, amount, due day, payer and validity days of a charge with a due date (R4 to R7, R10, R11).
  defp due_head(function, fields) do
    with {:ok, receiver} <- receiver(function, fields.receiver),
         {:ok, amount} <- amount(function, fields.amount),
         {:ok, due} <- due_date(function, fields.due_date),
         {:ok, payer} <- due_payer(function, fields.payer_tax_id, fields.payer_name),
         {:ok, days} <- validity(function, fields.validity_days) do
      {:ok, {receiver, amount, due, payer, days}}
    end
  end

  defp receiver(function, value) do
    with {:ok, text} <- required(function, "receiver", value) do
      if PixKey.valid?(text),
        do: {:ok, json_string(Normalise.trimmed(text))},
        else: {:error, bad(function, "receiver", "pixCharge.R4")}
    end
  end

  defp amount(function, value) do
    with {:ok, text} <- required(function, "amount", value),
         do: hundredths(function, "amount", "pixCharge.R5", text)
  end

  defp due_date(function, value) do
    with {:ok, text} <- required(function, "dueDate", value) do
      case IsoDate.parse_day(text) do
        nil -> {:error, bad(function, "dueDate", "pixCharge.R10")}
        day -> {:ok, day}
      end
    end
  end

  defp validity(function, value) do
    whole(function, "validityDays", "pixCharge.R11", @days, 30, value)
  end

  # The `devedor` member of a charge with a due date: the document, then the name (R6, R7).
  defp due_payer(function, tax_id, name) do
    with {:ok, id} <- required(function, "payerTaxId", tax_id),
         {:ok, document} <- document(function, id),
         {:ok, name} <- required(function, "payerName", name) do
      payer(function, document, name)
    end
  end

  # The `devedor` member of an immediate charge, which may have no payer. Both fields come together or not at all (R7).
  defp optional_payer(function, tax_id, name) do
    with {:ok, id} <- optional(function, "payerTaxId", tax_id),
         {:ok, document} <- optional_document(function, id),
         {:ok, name} <- optional(function, "payerName", name) do
      case {document, name} do
        {nil, nil} -> {:ok, ""}
        {nil, _name} -> {:error, bad(function, "payerName", "pixCharge.R7")}
        {_document, nil} -> {:error, bad(function, "payerName", "pixCharge.R7")}
        {document, name} -> payer(function, document, name)
      end
    end
  end

  defp optional_document(_function, nil), do: {:ok, nil}
  defp optional_document(function, id), do: document(function, id)

  # The `cpf` or `cnpj` member of the payer, without the mask (R6).
  defp document(function, id) do
    cond do
      Cpf.valid?(id) -> {:ok, ~s("cpf":"#{Cpf.parse!(id)}")}
      Cnpj.valid?(id) -> {:ok, ~s("cnpj":"#{Cnpj.parse!(id)}")}
      true -> {:error, bad(function, "payerTaxId", "pixCharge.R6")}
    end
  end

  defp payer(function, document, name) do
    with {:ok, quoted} <- quoted_text(function, "payerName", "pixCharge.R7", 200, name) do
      {:ok, ~s(,"devedor":{#{document},"nome":#{quoted}})}
    end
  end

  defp expiration(function, value) do
    with {:ok, seconds} <- whole(function, "expiration", "pixCharge.R8", @seconds, 86_400, value) do
      if seconds in 1..@max_seconds,
        do: {:ok, seconds},
        else: {:error, bad(function, "expiration", "pixCharge.R8")}
    end
  end

  # The fine, interest and rebate, in that order. A rebate is checked against the amount (R12 to R14).
  defp charges(function, fields, amount) do
    with {:ok, fine} <-
           pair(function, "fine", "pixCharge.R12", ~w(1 2), fields.fine_type, fields.fine_value),
         {:ok, interest} <-
           pair(
             function,
             "interest",
             "pixCharge.R13",
             ~w(1 2 3 4 5 6 7 8),
             fields.interest_type,
             fields.interest_value
           ),
         {:ok, rebate} <-
           pair(
             function,
             "rebate",
             "pixCharge.R14",
             ~w(1 2),
             fields.rebate_type,
             fields.rebate_value
           ),
         :ok <- under(function, "rebateValue", "pixCharge.R14", rebate, amount, ~w(1)) do
      {:ok, [{"multa", fine}, {"juros", interest}, {"abatimento", rebate}]}
    end
  end

  # The discount and the day it is paid until. The discount is checked against the amount, its date against the due day
  # (R15).
  defp discount_of(function, fields, amount, due) do
    with {:ok, discount} <-
           pair(
             function,
             "discount",
             "pixCharge.R15",
             ~w(1 2 3 4 5 6),
             fields.discount_type,
             fields.discount_value
           ),
         :ok <- under(function, "discountValue", "pixCharge.R15", discount, amount, ~w(1 3 4)),
         {:ok, until} <- discount_date(function, fields.discount_date, discount, due) do
      {:ok, {discount, until}}
    end
  end

  # The type and the value of a fine, interest, rebate or discount: both or neither. Nil when neither (R12 to R15).
  defp pair(function, name, rule, types, type, value) do
    type_name = name <> "Type"
    value_name = name <> "Value"

    with {:ok, type} <- optional(function, type_name, type),
         :ok <- known(function, type_name, rule, types, type),
         {:ok, value} <- optional(function, value_name, value) do
      pair_of(function, value_name, rule, type, value)
    end
  end

  defp pair_of(_function, _name, _rule, nil, nil), do: {:ok, nil}

  defp pair_of(function, name, rule, type, value) when type == nil or value == nil,
    do: {:error, bad(function, name, rule)}

  defp pair_of(function, name, rule, type, value) do
    with {:ok, cents} <- hundredths(function, name, rule, value), do: {:ok, {type, cents}}
  end

  defp known(_function, _name, _rule, _types, nil), do: :ok

  defp known(function, name, rule, types, type) do
    if type in types, do: :ok, else: {:error, bad(function, name, rule)}
  end

  # A rebate or discount is below the amount for the amount types, and below 100 percent for the others (R14, R15).
  defp under(_function, _name, _rule, nil, _amount, _types), do: :ok

  defp under(function, name, rule, {type, value}, amount, types) do
    limit = if type in types, do: amount, else: @hundred

    if value < limit, do: :ok, else: {:error, bad(function, name, rule)}
  end

  # The day of a discount of type 1 or 2 is required, and is not after the due day. Any other day is refused (R15).
  defp discount_date(function, value, discount, due) do
    with {:ok, text} <- optional(function, "discountDate", value) do
      day = IsoDate.parse_day(text)
      fixed? = match?({type, _value} when type in ["1", "2"], discount)
      wrong? = if fixed?, do: day == nil or day > due, else: text != nil

      if wrong?,
        do: {:error, bad(function, "discountDate", "pixCharge.R15")},
        else: {:ok, text}
    end
  end

  # The closing members: `chave` with the receiver, then the message for the payer. The brace is last (R9).
  defp closing(function, receiver, message) do
    with {:ok, text} <- optional(function, "message", message),
         {:ok, shown} <- shown(function, text) do
      {:ok, ~s(,"chave":#{receiver}#{shown}) <> "}"}
    end
  end

  defp shown(_function, nil), do: {:ok, ""}

  defp shown(function, text) do
    with {:ok, quoted} <- quoted_text(function, "message", "pixCharge.R9", 140, text),
         do: {:ok, ~s(,"solicitacaoPagador":#{quoted})}
  end

  # The `calendario` object of a charge with a due date, and the payer after it (R10, R11).
  defp calendar(due, days, payer) do
    ~s({"calendario":{"dataDeVencimento":"#{IsoDate.iso(due)}","validadeAposVencimento":#{days}}#{payer})
  end

  # The `valor` member: the amount, the fine, interest and rebate that are given, then the discount (R5, R12 to R15).
  defp valor(amount, charges, discount, until) do
    members =
      for {name, {type, value}} <- charges, into: "" do
        ~s(,"#{name}":{"modalidade":#{type},"valorPerc":#{money(value)}})
      end

    ~s(,"valor":{"original":#{money(amount)}#{members}#{discount_member(discount, until)}})
  end

  defp discount_member(nil, _until), do: ""

  defp discount_member({type, value}, until) do
    percent = ~s("valorPerc":#{money(value)})

    # A discount with a date is of type 1 or 2, and discount_date has checked that the date is there for it.
    how = if until, do: ~s("descontoDataFixa":[{"data":"#{until}",#{percent}}]), else: percent

    ~s(,"desconto":{"modalidade":#{type},#{how}})
  end

  # An amount above zero, in hundredths: up to 10 digits, a point and one or two places (R5, R12 to R15).
  defp hundredths(function, name, rule, text) do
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

  # A whole number, or `standard` when absent (R8, R11).
  defp whole(function, name, rule, shape, standard, value) do
    with {:ok, text} <- optional(function, name, value) do
      cond do
        text == nil -> {:ok, standard}
        Regex.match?(shape, text) -> {:ok, String.to_integer(text)}
        true -> {:error, bad(function, name, rule)}
      end
    end
  end

  # Text of up to `max` code points, with no control character, in JSON quotes (R2, R7, R9). It is not trimmed.
  defp quoted_text(function, name, rule, max, text) do
    count = length(String.codepoints(text))

    cond do
      count < 1 or count > max ->
        {:error, bad(function, name, rule)}

      Regex.match?(~r/[\x{0}-\x{1F}\x{7F}-\x{9F}]/u, text) ->
        {:error, bad(function, name, "pixCharge.R2")}

      true ->
        {:ok, json_string(text)}
    end
  end

  # The text of a field, or nil when it is absent. Any other value that is not text is R3.
  defp optional(function, name, value) do
    cond do
      value == nil -> {:ok, nil}
      is_binary(value) and String.valid?(value) -> {:ok, value}
      true -> {:error, bad(function, name, "pixCharge.R3")}
    end
  end

  defp required(function, name, value) do
    case optional(function, name, value) do
      {:ok, nil} -> {:error, bad(function, name, "pixCharge.R3")}
      result -> result
    end
  end

  defp json_string(text) do
    escaped = String.replace(text, ["\\", "\""], fn char -> "\\" <> char end)
    "\"" <> escaped <> "\""
  end

  # Hundredths as a JSON string with two places, such as "37.00".
  defp money(cents) do
    places =
      cents
      |> rem(100)
      |> to_string()
      |> String.pad_leading(2, "0")

    ~s("#{div(cents, 100)}.#{places}")
  end

  defp bad(function, field, rule) do
    Error.bad_argument(function, field, rule, "#{function}: bad #{field}")
  end
end
