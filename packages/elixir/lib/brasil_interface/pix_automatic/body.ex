# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.PixAutomatic.Body do
  @moduledoc false
  # The JSON bodies of a recurrence, its confirmation and its charges, written by hand (pixAutomatic.R3). The fields are
  # read in the order of their type, and the first wrong one is the error.

  alias BrasilInterface.Error
  alias BrasilInterface.IsoDate
  alias BrasilInterface.Normalise
  alias BrasilInterface.PixAutomatic.Id
  alias BrasilInterface.PixCharge
  alias BrasilInterface.PixFields

  @shape "pixAutomatic.R3"
  @frequencies ~w(SEMANAL MENSAL TRIMESTRAL SEMESTRAL ANUAL)
  @policies ~w(NAO_PERMITE PERMITE_3R_7D)
  @types ~w(CORRENTE POUPANCA PAGAMENTO)
  @time ~r/
    \A([0-9]{4}-[0-9]{2}-[0-9]{2})T
    (?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9](?:\.[0-9]+)?
    (?:Z|[+-](?:[01][0-9]|2[0-3]):[0-5][0-9])\z
  /x
  @ispb ~r/\A[0-9A-Z]{8}\z/
  @location ~r/\A[0-9]{1,16}\z/
  @max_location 9_007_199_254_740_991

  @doc "The JSON body that creates a recurrence, for `POST /rec` (pixAutomatic.R3)."
  @spec recurrence(map()) :: {:ok, String.t()} | {:error, Error.t()}
  def recurrence(fields) do
    function = "pixAutomatic.buildRecurrence"

    with {:ok, head} <- recurrence_head(function, fields),
         {:ok, ending} <- end_member(function, head.start, fields.end_date),
         {:ok, object} <- object_member(function, fields.description),
         {:ok, amount} <- amount_member(function, fields),
         {:ok, location} <- location_member(function, fields.location),
         {:ok, journey} <- journey_member(function, fields.txid) do
      link =
        ~s("vinculo":{"contrato":#{head.contract},"devedor":{#{head.document},"nome":#{head.name}}#{object}})

      calendar =
        ~s("calendario":{"dataInicial":"#{head.start}",#{ending}"periodicidade":"#{head.frequency}"})

      {:ok,
       ~s({#{link},#{calendar}#{amount},"politicaRetentativa":"#{head.policy}"#{location}#{journey}})}
    end
  end

  # The holder, the first day, the frequency and the retry policy, in the order of the type (R4 to R6).
  defp recurrence_head(function, fields) do
    with {:ok, contract} <-
           required_text(function, "contract", "pixAutomatic.R4", 35, fields.contract),
         {:ok, document} <- payer(function, fields.payer_tax_id, "pixAutomatic.R4"),
         {:ok, name} <-
           required_text(function, "payerName", "pixAutomatic.R4", 140, fields.payer_name),
         {:ok, start} <- required_day(function, "startDate", fields.start_date),
         {:ok, frequency} <-
           required_choice(
             function,
             "frequency",
             "pixAutomatic.R5",
             @frequencies,
             fields.frequency
           ),
         {:ok, policy} <-
           required_choice(
             function,
             "retryPolicy",
             "pixAutomatic.R5",
             @policies,
             fields.retry_policy
           ) do
      {:ok,
       %{
         contract: contract,
         document: document,
         name: name,
         start: start,
         frequency: frequency,
         policy: policy
       }}
    end
  end

  @doc "The JSON body that asks the payer to confirm a recurrence, for `POST /solicrec` (pixAutomatic.R3)."
  @spec confirmation(map()) :: {:ok, String.t()} | {:error, Error.t()}
  def confirmation(fields) do
    function = "pixAutomatic.buildConfirmation"

    with {:ok, id} <- recurrence_id(function, fields.recurrence_id),
         {:ok, expires_at} <- expiry(function, fields.expires_at),
         {:ok, document} <- payer(function, fields.payer_tax_id, "pixAutomatic.R11"),
         {:ok, ispb} <- ispb(function, fields.ispb),
         {:ok, account} <- account(function, fields.account),
         {:ok, branch} <-
           member(function, "branch", "agencia", "pixAutomatic.R11", 4, fields.branch) do
      calendar = ~s("calendario":{"dataExpiracaoSolicitacao":"#{expires_at}"})
      destination = "#{branch}#{account},#{document}"
      {:ok, ~s({#{id},#{calendar},"destinatario":{#{destination},"ispbParticipante":"#{ispb}"}})}
    end
  end

  @doc "The JSON body of a charge of a recurrence, for `PUT /cobr/{txid}` or `POST /cobr` (pixAutomatic.R3)."
  @spec charge(map()) :: {:ok, String.t()} | {:error, Error.t()}
  def charge(fields) do
    function = "pixAutomatic.buildCharge"

    with {:ok, id} <- recurrence_id(function, fields.recurrence_id),
         {:ok, amount} <- required_amount(function, "amount", fields.amount),
         {:ok, due} <- required_day(function, "dueDate", fields.due_date),
         {:ok, account} <- account(function, fields.account),
         {:ok, type} <-
           required_choice(
             function,
             "accountType",
             "pixAutomatic.R12",
             @types,
             fields.account_type
           ),
         {:ok, branch} <-
           member(function, "branch", "agencia", "pixAutomatic.R11", 4, fields.branch),
         {:ok, adjust} <- adjust(function, fields.adjust_to_business_day),
         {:ok, message} <-
           member(function, "message", "infoAdicional", "pixAutomatic.R4", 140, fields.message) do
      receiver = ~s("recebedor":{#{branch}#{account},"tipoConta":"#{type}"})
      calendar = ~s("calendario":{"dataDeVencimento":"#{due}"},"valor":{"original":#{amount}})
      {:ok, ~s({#{id},#{message}#{calendar},"ajusteDiaUtil":#{adjust},#{receiver}})}
    end
  end

  defp required(function, name, value), do: PixFields.required(function, name, @shape, value)
  defp optional(function, name, value), do: PixFields.optional(function, name, @shape, value)

  # A text field that must be there, in JSON quotes.
  defp required_text(function, name, rule, max, value) do
    with {:ok, text} <- required(function, name, value),
         do: PixFields.text(function, name, rule, max, text)
  end

  # A text field that may be absent: nil when it is.
  defp optional_text(function, name, rule, max, value) do
    with {:ok, text} <- optional(function, name, value) do
      if text, do: PixFields.text(function, name, rule, max, text), else: {:ok, nil}
    end
  end

  # The member `"json":"text",` with its comma, or nothing when the field is absent.
  defp member(function, name, json, rule, max, value) do
    with {:ok, text} <- optional_text(function, name, rule, max, value) do
      {:ok, if(text, do: ~s("#{json}":#{text},), else: "")}
    end
  end

  # A day that exists, as YYYY-MM-DD (R6).
  defp required_day(function, name, value) do
    with {:ok, text} <- required(function, name, value) do
      if valid_day?(text),
        do: {:ok, text},
        else: {:error, PixFields.bad(function, name, "pixAutomatic.R6")}
    end
  end

  defp valid_day?(text), do: IsoDate.parse_day(text) != nil

  defp required_choice(function, name, rule, codes, value) do
    with {:ok, text} <- required(function, name, value),
         do: choice(function, name, rule, codes, text)
  end

  defp choice(function, name, rule, codes, text) do
    if text in codes, do: {:ok, text}, else: {:error, PixFields.bad(function, name, rule)}
  end

  # The document of the payer, a CPF or a CNPJ (R4, R11).
  defp payer(function, value, rule) do
    with {:ok, id} <- required(function, "payerTaxId", value),
         do: PixFields.document(function, id, rule)
  end

  # The last day, with its comma, when it is given. It is not before the first day. ISO dates compare as text (R6).
  defp end_member(function, start, value) do
    with {:ok, text} <- optional(function, "endDate", value) do
      cond do
        text == nil -> {:ok, ""}
        valid_day?(text) and text >= start -> {:ok, ~s("dataFinal":"#{text}",)}
        true -> {:error, PixFields.bad(function, "endDate", "pixAutomatic.R6")}
      end
    end
  end

  # The description, when it is given, as the member `,"objeto"` (R4).
  defp object_member(function, value) do
    with {:ok, text} <- optional_text(function, "description", "pixAutomatic.R4", 35, value) do
      {:ok, if(text, do: ~s(,"objeto":#{text}), else: "")}
    end
  end

  # The `valor` member with its comma: the fixed amount, or the lowest maximum the payer can set. Not both (R7).
  defp amount_member(function, fields) do
    with {:ok, fixed} <- optional_amount(function, "amount", fields.amount),
         {:ok, floor} <- optional_amount(function, "minimumAmount", fields.minimum_amount) do
      case {fixed, floor} do
        {nil, nil} ->
          {:ok, ""}

        {amount, nil} ->
          {:ok, ~s(,"valor":{"valorRec":#{amount}})}

        {nil, minimum} ->
          {:ok, ~s(,"valor":{"valorMinimoRecebedor":#{minimum}})}

        {_amount, _minimum} ->
          {:error, PixFields.bad(function, "minimumAmount", "pixAutomatic.R7")}
      end
    end
  end

  defp required_amount(function, name, value) do
    with {:ok, text} <- required(function, name, value), do: money_of(function, name, text)
  end

  defp optional_amount(function, name, value) do
    with {:ok, text} <- optional(function, name, value) do
      if text, do: money_of(function, name, text), else: {:ok, nil}
    end
  end

  # An amount above zero, as the JSON string of its hundredths (R7).
  defp money_of(function, name, text) do
    with {:ok, cents} <- PixFields.hundredths(function, name, "pixAutomatic.R7", text),
         do: {:ok, PixFields.money(cents)}
  end

  # The number of the location, in 1 to 16 digits and at most 2^53 - 1, as a JSON number (R8).
  defp location_member(function, value) do
    with {:ok, text} <- optional(function, "location", value) do
      cond do
        text == nil ->
          {:ok, ""}

        Regex.match?(@location, text) and String.to_integer(text) <= @max_location ->
          {:ok, ~s(,"loc":#{String.to_integer(text)})}

        true ->
          {:error, PixFields.bad(function, "location", "pixAutomatic.R8")}
      end
    end
  end

  # The txid of the immediate charge the payer pays when authorising, as `ativacao`. It is not trimmed (R8).
  defp journey_member(function, value) do
    with {:ok, txid} <- optional(function, "txid", value) do
      cond do
        txid == nil ->
          {:ok, ""}

        PixCharge.valid_txid?(txid) and Normalise.trimmed(txid) == txid ->
          {:ok, ~s(,"ativacao":{"dadosJornada":{"txid":"#{txid}"}})}

        true ->
          {:error, PixFields.bad(function, "txid", "pixAutomatic.R8")}
      end
    end
  end

  # The recurrence id, trimmed, as `idRec` (R9).
  defp recurrence_id(function, value) do
    with {:ok, text} <- required(function, "recurrenceId", value) do
      id = Normalise.trimmed(text)

      if Id.valid?(id),
        do: {:ok, ~s("idRec":"#{id}")},
        else: {:error, PixFields.bad(function, "recurrenceId", "pixAutomatic.R9")}
    end
  end

  # The time the request expires: RFC 3339 with `T`, and `Z` or an offset, on a day that exists (R10).
  defp expiry(function, value) do
    with {:ok, text} <- required(function, "expiresAt", value) do
      if expires_on_day?(text),
        do: {:ok, text},
        else: {:error, PixFields.bad(function, "expiresAt", "pixAutomatic.R10")}
    end
  end

  defp expires_on_day?(text) do
    case Regex.run(@time, text, capture: :all_but_first) do
      [day] -> valid_day?(day)
      nil -> false
    end
  end

  defp ispb(function, value) do
    with {:ok, text} <- required(function, "ispb", value) do
      if Regex.match?(@ispb, text),
        do: {:ok, text},
        else: {:error, PixFields.bad(function, "ispb", "pixAutomatic.R11")}
    end
  end

  defp account(function, value) do
    with {:ok, text} <- required_text(function, "account", "pixAutomatic.R11", 20, value),
         do: {:ok, ~s("conta":#{text})}
  end

  # Whether a due date that is not a business day moves to the next one. Without it, `true` (R13).
  defp adjust(function, value) do
    with {:ok, text} <- optional(function, "adjustToBusinessDay", value),
         do:
           choice(
             function,
             "adjustToBusinessDay",
             "pixAutomatic.R13",
             ~w(true false),
             text || "true"
           )
  end
end
