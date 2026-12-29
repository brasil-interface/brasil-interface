# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.MdfeKey do
  @moduledoc """
  MDF-e access key: 44 characters, shown in groups of four (mdfeKey.R1 to mdfeKey.R18).

  The model is always 58. `valid?/1` checks the shape, the model and the check digit. `format/1`
  and `parse/1` check the shape and the model only. `get_info/1` needs a valid check digit. `build/1`
  takes the fields and computes the check digit; it has no `model` field.
  """

  alias BrasilInterface.Cnpj
  alias BrasilInterface.Error
  alias BrasilInterface.TransportKey

  defmodule Info do
    @moduledoc "The fields of a valid MDF-e access key (mdfeKey.R6, mdfeKey.R7)."
    defstruct [
      :uf,
      :year_month,
      :issuer,
      :model,
      :series,
      :number,
      :emission_type,
      :numeric_code,
      :check_digit
    ]

    @type t :: %__MODULE__{
            uf: String.t(),
            year_month: String.t(),
            issuer: String.t(),
            model: String.t(),
            series: String.t(),
            number: String.t(),
            emission_type: String.t(),
            numeric_code: String.t(),
            check_digit: String.t()
          }
  end

  defmodule Input do
    @moduledoc "The fields of an MDF-e access key (mdfeKey.build), all text (mdfeKey.R11)."
    defstruct [
      :uf,
      :year_month,
      :issuer,
      :series,
      :number,
      :emission_type,
      :numeric_code
    ]

    @type t :: %__MODULE__{
            uf: String.t(),
            year_month: String.t(),
            issuer: String.t(),
            series: String.t(),
            number: String.t(),
            emission_type: String.t(),
            numeric_code: String.t()
          }
  end

  @person_series Enum.map(920..969, &Integer.to_string/1)
  @kind %{domain: "mdfeKey", models: %{"58" => ~w(1 2 3)}, first_year: 2012}

  @doc "Whether `value` is an MDF-e access key with a valid model and check digit (mdfeKey.R1 to mdfeKey.R6). A bad value gives `false`."
  @spec valid?(String.t()) :: boolean()
  def valid?(value), do: TransportKey.valid?(@kind, value)

  @doc "Return the 44 characters in groups of four, separated by one space. The check digit is not checked."
  @spec format(String.t()) :: {:ok, String.t()} | {:error, Error.t()}
  def format(value), do: TransportKey.format(@kind, value)

  @doc "Like `format/1`, raising on error."
  @spec format!(String.t()) :: String.t()
  def format!(value) do
    value
    |> format()
    |> Error.unwrap!()
  end

  @doc "Return the 44-character canonical form. The check digit is not checked."
  @spec parse(String.t()) :: {:ok, String.t()} | {:error, Error.t()}
  def parse(value), do: TransportKey.parse(@kind, value)

  @doc "Like `parse/1`, raising on error."
  @spec parse!(String.t()) :: String.t()
  def parse!(value) do
    value
    |> parse()
    |> Error.unwrap!()
  end

  @doc "The fields of a valid MDF-e access key (mdfeKey.R6, mdfeKey.R7). A wrong check digit gives `invalid_check_digit`."
  @spec get_info(String.t()) :: {:ok, Info.t()} | {:error, Error.t()}
  def get_info(value) do
    with {:ok, fields} <- TransportKey.get_info(@kind, value), do: {:ok, struct(Info, fields)}
  end

  @doc "Like `get_info/1`, raising on error."
  @spec get_info!(String.t()) :: Info.t()
  def get_info!(value) do
    value
    |> get_info()
    |> Error.unwrap!()
  end

  @doc "Build an MDF-e access key from its fields and compute the check digit (mdfeKey.R11 to mdfeKey.R18). A wrong field gives `invalid_argument`."
  @spec build(term()) :: {:ok, String.t()} | {:error, Error.t()}
  def build(fields) do
    with {:ok, key} <- TransportKey.build(@kind, fields, "58") do
      if series_fits?(Cnpj.valid?(fields.issuer), key), do: {:ok, key}, else: bad_series()
    end
  end

  @doc "Like `build/1`, raising on error."
  @spec build!(term()) :: String.t()
  def build!(fields) do
    fields
    |> build()
    |> Error.unwrap!()
  end

  # Whether the series is one of a company, or of a person: 920 to 969, or any in the emission type 3 (R18).
  defp series_fits?(company, key) do
    reserved = binary_part(key, 22, 3) in @person_series
    if company, do: not reserved, else: reserved or binary_part(key, 34, 1) == "3"
  end

  defp bad_series do
    {:error,
     Error.bad_argument(
       "mdfeKey.build",
       "series",
       "mdfeKey.R18",
       "mdfeKey.build: the series does not fit the issuer"
     )}
  end
end
