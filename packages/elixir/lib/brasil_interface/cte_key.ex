# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.CteKey do
  @moduledoc """
  CT-e access key: 44 characters, shown in groups of four (cteKey.R1 to cteKey.R17).

  The model is 57 (CT-e), 64 (GTV-e) or 67 (CT-e OS). `valid?/1` checks the shape, the model and
  the check digit. `format/1` and `parse/1` check the shape and the model only. `get_info/1` needs
  a valid check digit. `build/1` takes the fields and computes the check digit.
  """

  alias BrasilInterface.Error
  alias BrasilInterface.TransportKey

  defmodule Info do
    @moduledoc "The fields of a valid CT-e access key (cteKey.R6, cteKey.R7)."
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
    @moduledoc "The fields of a CT-e access key (cteKey.build), all text (cteKey.R11)."
    defstruct [
      :uf,
      :year_month,
      :issuer,
      :model,
      :series,
      :number,
      :emission_type,
      :numeric_code
    ]

    @type t :: %__MODULE__{
            uf: String.t(),
            year_month: String.t(),
            issuer: String.t(),
            model: String.t(),
            series: String.t(),
            number: String.t(),
            emission_type: String.t(),
            numeric_code: String.t()
          }
  end

  @kind %{
    domain: "cteKey",
    models: %{"57" => ~w(1 3 4 5 7 8), "64" => ~w(1 2 7 8), "67" => ~w(1 5 7 8)},
    first_year: 2009
  }

  @doc "Whether `value` is a CT-e access key with a valid model and check digit (cteKey.R1 to cteKey.R6). A bad value gives `false`."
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

  @doc "The fields of a valid CT-e access key (cteKey.R6, cteKey.R7). A wrong check digit gives `invalid_check_digit`."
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

  @doc "Build a CT-e access key from its fields and compute the check digit (cteKey.R11). A wrong field gives `invalid_argument`."
  @spec build(term()) :: {:ok, String.t()} | {:error, Error.t()}
  def build(fields), do: TransportKey.build(@kind, fields)

  @doc "Like `build/1`, raising on error."
  @spec build!(term()) :: String.t()
  def build!(fields) do
    fields
    |> build()
    |> Error.unwrap!()
  end
end
