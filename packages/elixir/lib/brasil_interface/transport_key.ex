# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.TransportKey do
  @moduledoc false
  # The access key of a transport document: CT-e (cteKey) and MDF-e (mdfeKey). The layout and the
  # check digit are the NF-e key's. A kind says what differs: its domain, its models with their
  # emission types (R5, R16) and its first year (R13).

  alias BrasilInterface.Cnpj
  alias BrasilInterface.Cpf
  alias BrasilInterface.Digits
  alias BrasilInterface.Error
  alias BrasilInterface.Normalise

  @type kind :: %{
          domain: String.t(),
          models: %{String.t() => [String.t()]},
          first_year: pos_integer()
        }

  @layout ~r/\A[0-9]{6}[A-Z0-9]{12}[0-9]{26}\z/
  @mask "dddd dddd dddd dddd dddd dddd dddd dddd dddd dddd dddd"
  # The 27 IBGE codes of the UFs (R12).
  @uf ~r/\A(?:1[1-7]|2[1-9]|3[1235]|4[123]|5[0123])\z/
  @year_month ~r/\A20[0-9]{2}-(?:0[1-9]|1[0-2])\z/
  @padded_cpf ~r/\A000[0-9]{11}\z/
  @zeros ~r/\A0+\z/
  @series ~r/\A[0-9]{1,3}\z/
  @number ~r/\A(?!0+\z)[0-9]{1,9}\z/
  @numeric_code ~r/\A[0-9]{8}\z/

  # In the order of the key, which is the order they are checked in (R11): field, its spec name, its rule.
  @fields [
    {:uf, "uf", "R12"},
    {:year_month, "yearMonth", "R13"},
    {:issuer, "issuer", "R14"},
    {:model, "model", "R5"},
    {:series, "series", "R15"},
    {:number, "number", "R15"},
    {:emission_type, "emissionType", "R16"},
    {:numeric_code, "numericCode", "R17"}
  ]

  @doc "Whether `value` is a key of `kind` with a valid check digit. A bad value gives `false`."
  @spec valid?(kind(), String.t()) :: boolean()
  def valid?(kind, value) do
    case canonical(kind, "#{kind.domain}.isValid", value) do
      {:ok, s} -> check_ok?(s)
      {:error, _error} -> false
    end
  end

  @doc "The 44 characters in groups of four. The check digit is not checked."
  @spec format(kind(), String.t()) :: {:ok, String.t()} | {:error, Error.t()}
  def format(kind, value) do
    with {:ok, s} <- canonical(kind, "#{kind.domain}.format", value),
         do: {:ok, Digits.mask(@mask, s)}
  end

  @doc "The 44-character canonical form. The check digit is not checked."
  @spec parse(kind(), String.t()) :: {:ok, String.t()} | {:error, Error.t()}
  def parse(kind, value), do: canonical(kind, "#{kind.domain}.parse", value)

  @doc "The fields of a valid key, as a map with the struct's keys. A wrong check digit gives `invalid_check_digit`."
  @spec get_info(kind(), String.t()) :: {:ok, map()} | {:error, Error.t()}
  def get_info(kind, value) do
    function = "#{kind.domain}.getInfo"

    with {:ok, s} <- canonical(kind, function, value),
         :ok <- verify(kind, function, s),
         do: {:ok, info(s)}
  end

  @doc """
  Builds a key from a map of the fields (R11). The first wrong one gives `invalid_argument`. `only` is the
  model of a kind that has just one: the fields need no `model`.
  """
  @spec build(kind(), term(), String.t() | nil) :: {:ok, String.t()} | {:error, Error.t()}
  def build(kind, fields, only \\ nil)

  def build(kind, fields, only) when is_map(fields) do
    given = if only, do: Map.put(fields, :model, only), else: fields

    with {:ok, body} <- fields_text(kind, given, @fields, "") do
      digit =
        body
        |> Digits.key_check_digit()
        |> Integer.to_string()

      {:ok, body <> digit}
    end
  end

  def build(kind, _fields, _only) do
    {:error,
     Error.bad_argument(
       "#{kind.domain}.build",
       "fields",
       "#{kind.domain}.R11",
       "#{kind.domain}.build: fields must be a map"
     )}
  end

  # The 44 characters, upper case, with the layout (R4) and the model (R5) checked. Symbols (R2) and
  # length (R1) are checked first.
  defp canonical(kind, function, value) do
    steps = [
      symbol: "#{kind.domain}.R2",
      alphabet: "#{kind.domain}.R1",
      length: "#{kind.domain}.R1",
      chars: "0-9A-Z",
      size: 44
    ]

    with {:ok, s} <-
           Normalise.canonical(function, value, " ", @layout, "#{kind.domain}.R4", steps),
         :ok <- model(kind, function, s),
         do: {:ok, s}
  end

  defp model(kind, function, s) do
    if Map.has_key?(kind.models, binary_part(s, 20, 2)),
      do: :ok,
      else:
        {:error,
         Error.new(
           :invalid_input,
           function,
           "#{function}: model is not one of the kind's",
           "#{kind.domain}.R5"
         )}
  end

  defp check_ok?(s) do
    body = binary_part(s, 0, 43)
    Digits.key_check_digit(body) == Digits.value_at(s, 43)
  end

  defp verify(kind, function, s) do
    if check_ok?(s),
      do: :ok,
      else:
        {:error,
         Error.new(
           :invalid_check_digit,
           function,
           "#{function}: check digit does not match",
           "#{kind.domain}.R6"
         )}
  end

  defp info(s) do
    %{
      uf: binary_part(s, 0, 2),
      year_month: "20" <> binary_part(s, 2, 2) <> "-" <> binary_part(s, 4, 2),
      issuer: binary_part(s, 6, 14),
      model: binary_part(s, 20, 2),
      series: binary_part(s, 22, 3),
      number: binary_part(s, 25, 9),
      emission_type: binary_part(s, 34, 1),
      numeric_code: binary_part(s, 35, 8),
      check_digit: binary_part(s, 43, 1)
    }
  end

  # The characters of each field in the key, in order. `body` is what the fields before it wrote.
  defp fields_text(_kind, _given, [], body), do: {:ok, body}

  defp fields_text(kind, given, [{name, camel, rule} | rest], body) do
    value = Map.get(given, name)

    case read_field(name, value, kind, body) do
      nil ->
        rule = if is_binary(value), do: rule, else: "R11"
        function = "#{kind.domain}.build"

        {:error,
         Error.bad_argument(
           function,
           camel,
           "#{kind.domain}.#{rule}",
           "#{function}: bad #{camel}"
         )}

      text ->
        fields_text(kind, given, rest, body <> text)
    end
  end

  # The characters a field writes into the key, or nil when it breaks its rule. A value that is not text
  # breaks R11, which the caller names.
  defp read_field(_name, value, _kind, _body) when not is_binary(value), do: nil

  defp read_field(:uf, value, _kind, _body), do: if(Regex.match?(@uf, value), do: value)

  defp read_field(:year_month, value, kind, _body) do
    if Regex.match?(@year_month, value) and year_of(value) >= kind.first_year,
      do: binary_part(value, 2, 2) <> binary_part(value, 5, 2)
  end

  defp read_field(:issuer, value, _kind, _body), do: issuer(value)

  defp read_field(:model, value, kind, _body),
    do: if(Map.has_key?(kind.models, value), do: value)

  defp read_field(:series, value, _kind, _body),
    do: if(Regex.match?(@series, value), do: String.pad_leading(value, 3, "0"))

  defp read_field(:number, value, _kind, _body),
    do: if(Regex.match?(@number, value), do: String.pad_leading(value, 9, "0"))

  defp read_field(:emission_type, value, kind, body) do
    if value in Map.get(kind.models, binary_part(body, 20, 2), []), do: value
  end

  defp read_field(:numeric_code, value, _kind, _body),
    do: if(Regex.match?(@numeric_code, value), do: value)

  # The year of a `YYYY-MM` that has passed the layout check.
  defp year_of(value) do
    value
    |> binary_part(0, 4)
    |> String.to_integer()
  end

  # The 14 characters of an issuer: a CNPJ (not all zeros), or a CPF after three zeros (R14). The CNPJ
  # is tried first.
  defp issuer(value) do
    if Cnpj.valid?(value) do
      company = Cnpj.parse!(value)
      if Regex.match?(@zeros, company), do: nil, else: company
    else
      person = if Regex.match?(@padded_cpf, value), do: binary_part(value, 3, 11), else: value
      if Cpf.valid?(person), do: "000" <> Cpf.parse!(person)
    end
  end
end
