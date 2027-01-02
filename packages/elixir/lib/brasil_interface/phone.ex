# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Phone do
  @moduledoc """
  Brazilian phone number under the Anatel numbering plan (phone.R1 to phone.R19).

  A fixed number has 10 digits (DDD and 8 digits), a mobile or SCM one 11 digits (DDD and 9 digits).
  The prefixes and the days they hold are data (phone.R17). `+` is never a separator: only the leading `+55` is removed
  by `remove_international_dialing_code/1` (phone.R9).
  """

  alias BrasilInterface.Data
  alias BrasilInterface.Digits
  alias BrasilInterface.Error
  alias BrasilInterface.IsoDate
  alias BrasilInterface.Normalise
  alias BrasilInterface.Options

  @separators "() -"
  @shape ~r/\A[0-9]{10,11}\z/

  @typedoc "An option of generate: `formatted: true` returns the masked form."
  @type generate_option :: {:formatted, boolean()}

  @typedoc "An option of valid?, valid_landline? and valid_mobile?: `as_of` is an ISO date (phone.R19)."
  @type valid_option :: {:as_of, String.t() | nil}

  @doc """
  Whether `value` is a valid phone number (phone.R1 to phone.R6, phone.R8). A bad value is `false`.

  With `as_of` only the prefixes that hold on that day count (phone.R19). Without it, a number counts if it is
  valid before or after 1 March 2027 (phone.R17). A bad `as_of` raises `invalid_argument`.
  """
  @spec valid?(String.t(), [valid_option()]) :: boolean()
  def valid?(value, opts \\ []), do: valid_kind("phone.isValid", value, opts) != nil

  @doc "Whether `value` is a valid fixed number (phone.R13). Takes the options of `valid?/2`."
  @spec valid_landline?(String.t(), [valid_option()]) :: boolean()
  def valid_landline?(value, opts \\ []),
    do: valid_kind("phone.isValidLandline", value, opts) == "landline"

  @doc "Whether `value` is a valid mobile number (phone.R14). Takes the options of `valid?/2`."
  @spec valid_mobile?(String.t(), [valid_option()]) :: boolean()
  def valid_mobile?(value, opts \\ []),
    do: valid_kind("phone.isValidMobile", value, opts) == "mobile"

  @doc """
  Whether `value` is a CNG service number: 10 digits after trim and separators, in series 300, 303, 500, 800 or 900
  (phone.R15). No DDD check, and a 3-digit utility code is not one (phone.R16).
  """
  @spec valid_service?(String.t()) :: boolean()
  def valid_service?(value) do
    match?(
      {:ok, <<series::binary-size(3), _seven::binary-size(7)>>}
      when series in ~w(300 303 500 800 900),
      canonical("phone.isValidService", value)
    )
  end

  @doc """
  Return the display mask `DD NNNN-NNNN` (fixed) or `DD NNNNN-NNNN` (9 digits). Checks the subscriber, not the DDD.
  """
  @spec format(String.t()) :: {:ok, String.t()} | {:error, Error.t()}
  def format(value) do
    with {:ok, s} <- canonical("phone.format", value),
         :ok <- subscriber(s, "phone.format"),
         do: {:ok, mask(s)}
  end

  @doc """
  The canonical form (digits only, DDD and subscriber) of a value that passes the shape and subscriber checks of
  `format/1`, without the DDD check (phone.R11).
  """
  @spec parse(String.t()) :: {:ok, String.t()} | {:error, Error.t()}
  def parse(value) do
    with {:ok, s} <- canonical("phone.parse", value),
         :ok <- subscriber(s, "phone.parse"),
         do: {:ok, s}
  end

  @doc "Like `format/1`, raising on error."
  @spec format!(String.t()) :: String.t()
  def format!(value) do
    value
    |> format()
    |> Error.unwrap!()
  end

  @doc """
  Remove a leading `+55` and the blanks after it (phone.R9). Any other value comes back trimmed and
  unchanged. An empty value, or nothing left after `+55`, is an error.
  """
  @spec remove_international_dialing_code(String.t()) :: {:ok, String.t()} | {:error, Error.t()}
  def remove_international_dialing_code(value) do
    case Normalise.bounded(value) do
      text when text in [nil, ""] -> {:error, dialing_error("value is empty")}
      "+55" <> rest -> without_dialing_code(rest)
      text -> {:ok, text}
    end
  end

  @doc "Like `remove_international_dialing_code/1`, raising on error."
  @spec remove_international_dialing_code!(String.t()) :: String.t()
  def remove_international_dialing_code!(value) do
    value
    |> remove_international_dialing_code()
    |> Error.unwrap!()
  end

  @doc "Return a random valid mobile number, masked with `formatted: true`. Test data only."
  @spec generate([generate_option()]) :: String.t()
  def generate(opts \\ []) do
    %{formatted: formatted} = Options.take!("phone.generate", opts, formatted: {:boolean, false})

    ddd =
      Data.phone_area_codes()
      |> Map.keys()
      |> Enum.random()

    s = ddd <> "9" <> Digits.random(8, Digits.digits())
    if formatted, do: mask(s), else: s
  end

  # The kind of subscriber of a valid number: a DDD from the table and a prefix that holds, else nil.
  # `as_of` is checked first (phone.R19).
  defp valid_kind(function, value, opts) do
    %{as_of: as_of} = Options.take!(function, opts, as_of: {:any, nil})

    if as_of != nil and IsoDate.parse_day(as_of) == nil do
      message = "#{function}: asOf is not an ISO date"
      raise Error.bad_argument(function, "asOf", "C-OPT-2", message)
    end

    with {:ok, s} <- canonical(function, value),
         true <- Map.has_key?(Data.phone_area_codes(), ddd(s)) do
      kind_of(s, as_of)
    else
      _invalid -> nil
    end
  end

  # The canonical form (C-NORM-6). A `+` is never a separator, so it is a symbol (phone.R2).
  defp canonical(function, value),
    do:
      Normalise.canonical(
        function,
        value,
        @separators,
        @shape,
        "phone.R1",
        symbol: "phone.R2",
        alphabet: "phone.R1",
        length: "phone.R1",
        chars: "0-9"
      )

  defp without_dialing_code(rest) do
    case Normalise.trim(rest) do
      "" -> {:error, dialing_error("nothing after +55")}
      trimmed -> {:ok, trimmed}
    end
  end

  defp dialing_error(message),
    do:
      Error.new(
        :invalid_input,
        "phone.removeInternationalDialingCode",
        "phone.removeInternationalDialingCode: #{message}",
        "phone.R9"
      )

  defp subscriber(s, function) do
    if kind_of(s, nil) do
      :ok
    else
      rule = if byte_size(s) == 11, do: "phone.R4", else: "phone.R5"

      {:error,
       Error.new(:invalid_input, function, "#{function}: subscriber shape is wrong", rule)}
    end
  end

  # The kind of subscriber of a canonical number, or nil when no prefix fits (phone.R4, R5, R18). Only the prefixes
  # that hold on `date` count, or every prefix without one (phone.R17).
  defp kind_of(<<_ddd::binary-size(2), subscriber::binary>>, date) do
    landline? = byte_size(subscriber) == 8

    Enum.find_value(Data.phone_subscribers(), fn [kind, prefix, from, until] ->
      fits? = if landline?, do: kind == "landline", else: kind != "landline"

      if fits? and String.starts_with?(subscriber, prefix) and holds?(date, from, until),
        do: kind
    end)
  end

  defp holds?(nil, _from, _until), do: true
  defp holds?(date, from, until), do: (from || date) <= date and date <= (until || date)

  defp ddd(<<ddd::binary-size(2), _rest::binary>>), do: ddd

  defp mask(s) do
    pattern = if byte_size(s) == 10, do: "dd dddd-dddd", else: "dd ddddd-dddd"
    Digits.mask(pattern, s)
  end
end
