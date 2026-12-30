# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.NfseDps do
  @moduledoc """
  National NFS-e DPS 45-character identifier (`TSIdDPS`, valid for v1.01 and v1.02; nfseDps.R1 to
  nfseDps.R3).
  """

  alias BrasilInterface.Error
  alias BrasilInterface.Normalise

  defmodule IdInput do
    @moduledoc "Input fields for `build_id/1` (`TSIdDPS`, nfseDps.R3)."
    @enforce_keys [:municipality_code, :insc_type, :insc, :series, :number]
    defstruct [:municipality_code, :insc_type, :insc, :series, :number]

    @type t :: %__MODULE__{
            municipality_code: String.t() | nil,
            insc_type: String.t() | nil,
            insc: String.t() | nil,
            series: String.t() | nil,
            number: String.t() | nil
          }
  end

  defmodule Info do
    @moduledoc "Parsed fields of a National NFS-e DPS identifier (`TSIdDPS`, nfseDps.R2)."
    defstruct [:municipality_code, :insc_type, :insc, :series, :number]

    @type t :: %__MODULE__{
            municipality_code: String.t(),
            insc_type: String.t(),
            insc: String.t(),
            series: String.t(),
            number: String.t()
          }
  end

  @separators " "
  @shape ~r/\ADPS[0-9]{7}(?:1000[0-9]{11}|2[0-9A-Z]{14})[0-9]{20}\z/
  @mun_pattern ~r/\A[0-9]{7}\z/
  @cpf_pattern ~r/\A[0-9]{11}\z/
  @cnpj_pattern ~r/\A[0-9A-Z]{14}\z/
  @series_pattern ~r/\A[0-9]{1,5}\z/
  @number_pattern ~r/\A[0-9]{1,15}\z/

  @doc "Whether `value` is a valid 45-char National NFS-e DPS identifier (nfseDps.R1). A bad value gives `false`."
  @spec valid_id?(term()) :: boolean()
  def valid_id?(value) do
    case Normalise.canonical("nfseDps.isValidId", value, @separators, @shape, "nfseDps.R1") do
      {:ok, _s} -> true
      {:error, _error} -> false
    end
  end

  @doc "Parses a valid 45-char DPS identifier into its fields (nfseDps.R1, nfseDps.R2)."
  @spec parse_id(term()) :: {:ok, Info.t()} | {:error, Error.t()}
  def parse_id(value) do
    with {:ok, s} <-
           Normalise.canonical("nfseDps.parseId", value, @separators, @shape, "nfseDps.R1") do
      <<"DPS", municipality_code::binary-size(7), insc_type::binary-size(1),
        raw_insc::binary-size(14), series::binary-size(5), number::binary-size(15)>> = s

      insc =
        if insc_type == "1",
          do: binary_part(raw_insc, 3, 11),
          else: raw_insc

      {:ok,
       %Info{
         municipality_code: municipality_code,
         insc_type: insc_type,
         insc: insc,
         series: series,
         number: number
       }}
    end
  end

  @doc "Like `parse_id/1`, raising on error."
  @spec parse_id!(term()) :: Info.t()
  def parse_id!(value) do
    value
    |> parse_id()
    |> Error.unwrap!()
  end

  @doc "Builds a 45-char National NFS-e DPS identifier from its fields (nfseDps.R3)."
  @spec build_id(term()) :: {:ok, String.t()} | {:error, Error.t()}
  def build_id(%IdInput{} = fields) do
    with {:ok, mun} <-
           check_pattern(fields.municipality_code, @mun_pattern, "invalid municipalityCode"),
         {:ok, tp, padded_insc} <- validate_insc(fields.insc_type, fields.insc),
         {:ok, ser} <- check_pattern(fields.series, @series_pattern, "invalid series or number"),
         {:ok, num} <- check_pattern(fields.number, @number_pattern, "invalid series or number") do
      {:ok, format_dps_id(mun, tp, padded_insc, ser, num)}
    end
  end

  def build_id(_other) do
    {:error,
     Error.bad_argument(
       "nfseDps.buildId",
       "fields",
       "C-OPT-1",
       "nfseDps.buildId: fields must be an object"
     )}
  end

  defp format_dps_id(mun, tp, padded_insc, ser, num) do
    "DPS" <>
      mun <>
      tp <>
      padded_insc <>
      String.pad_leading(ser, 5, "0") <>
      String.pad_leading(num, 15, "0")
  end

  @doc "Like `build_id/1`, raising on error."
  @spec build_id!(IdInput.t()) :: String.t()
  def build_id!(fields) do
    fields
    |> build_id()
    |> Error.unwrap!()
  end

  defp check_pattern(value, pattern, detail) do
    with {:ok, trimmed} <- trimmed_text(value, detail) do
      if trimmed =~ pattern, do: {:ok, trimmed}, else: build_error(detail)
    end
  end

  defp validate_insc(insc_type, insc) do
    with {:ok, tp} <- trimmed_text(insc_type, "invalid inscType"),
         {:ok, doc} <- trimmed_text(insc, "invalid insc"),
         {:ok, padded} <- pad_insc(tp, ascii_upper(doc)) do
      {:ok, tp, padded}
    end
  end

  defp trimmed_text(value, detail) do
    if is_binary(value) and String.valid?(value),
      do: {:ok, Normalise.trim(value)},
      else: build_error(detail)
  end

  defp pad_insc("1", doc) do
    if doc =~ @cpf_pattern,
      do: {:ok, "000" <> doc},
      else: build_error("invalid CPF insc")
  end

  defp pad_insc("2", doc) do
    if doc =~ @cnpj_pattern,
      do: {:ok, doc},
      else: build_error("invalid CNPJ insc")
  end

  defp pad_insc(_tp, _doc), do: build_error("invalid inscType")

  defp ascii_upper(s) do
    s
    |> String.to_charlist()
    |> Enum.map(fn
      c when c in ?a..?z -> c - 32
      c -> c
    end)
    |> List.to_string()
  end

  defp build_error(detail) do
    {:error,
     Error.new(:invalid_input, "nfseDps.buildId", "nfseDps.buildId: #{detail}", "nfseDps.R3")}
  end
end
