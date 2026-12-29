# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.DocumentScan do
  @moduledoc """
  Finds the CPFs and CNPJs in a text, and masks them (documentScan.R1 to R10).

  A document written in another form, such as with spaces between the groups, is not found.
  About 1 in 100 other 11-digit numbers passes as a CPF, so this is help, not proof that a text is clean.
  """

  alias BrasilInterface.Cnpj
  alias BrasilInterface.Cpf
  alias BrasilInterface.Error

  defmodule Match do
    @moduledoc "A CPF or CNPJ that `find/1` found in a text (documentScan.R7)."
    @enforce_keys [:type, :value, :start, :end]
    defstruct @enforce_keys

    @type t :: %__MODULE__{
            type: String.t(),
            value: String.t(),
            start: non_neg_integer(),
            end: non_neg_integer()
          }
  end

  @max_code_points 1_000_000
  # R2 to R4: a CNPJ (group 1) or a CPF, each printed separator optional, with no ASCII letter or digit next to it.
  @candidate ~r/(?<![0-9A-Za-z])(?:([0-9A-Za-z]{2}\.?[0-9A-Za-z]{3}\.?[0-9A-Za-z]{3}\/?[0-9A-Za-z]{4}-?[0-9]{2})|[0-9]{3}\.?[0-9]{3}\.?[0-9]{3}-?[0-9]{2})(?![0-9A-Za-z])/

  @doc """
  The valid CPFs and CNPJs of the text, in text order, with their positions in code points, counted from zero.

  Returns `{:error, %Error{kind: :invalid_input}}` for a value that is not text, has a lone surrogate, or is over
  1,000,000 code points (documentScan.R1).
  """
  @spec find(term()) :: {:ok, [Match.t()]} | {:error, Error.t()}
  def find(text) do
    with {:ok, found} <- scan("documentScan.find", text) do
      {:ok, positions(text, found, 0, 0)}
    end
  end

  @doc "Like `find/1`, raising on error."
  @spec find!(term()) :: [Match.t()]
  def find!(text) do
    text
    |> find()
    |> Error.unwrap!()
  end

  @doc """
  The text with each valid CPF as `***.ddd.ddd-**` and each valid CNPJ as `**.***.***/****-**`. The rest does not change.

  Returns `{:error, %Error{kind: :invalid_input}}` as `find/1` does.
  """
  @spec mask(term()) :: {:ok, String.t()} | {:error, Error.t()}
  def mask(text) do
    with {:ok, found} <- scan("documentScan.mask", text) do
      masked = hide(text, found, 0)
      {:ok, IO.iodata_to_binary(masked)}
    end
  end

  @doc "Like `mask/1`, raising on error."
  @spec mask!(term()) :: String.t()
  def mask!(text) do
    text
    |> mask()
    |> Error.unwrap!()
  end

  # documentScan.R1: text, valid UTF-8 (so no lone surrogate), at most 1,000,000 code points.
  defp scan(function, text) do
    cond do
      not is_binary(text) or not String.valid?(text) ->
        {:error,
         Error.new(:invalid_input, function, "#{function}: value is not text", "documentScan.R1")}

      code_points(text) > @max_code_points ->
        message = "#{function}: value is over 1,000,000 code points"
        {:error, Error.new(:invalid_input, function, message, "documentScan.R1")}

      true ->
        {:ok, matches(text, 0, [])}
    end
  end

  # The matches from byte `offset` on, left to right, as {type, value, from, to} in bytes (R5, R6).
  defp matches(text, offset, acc) do
    case Regex.run(@candidate, text, return: :index, offset: offset) do
      nil ->
        Enum.reverse(acc)

      [{from, len} | group] ->
        case judge(text, from, len, group) do
          {:ok, found} -> matches(text, from + len, [found | acc])
          :error -> matches(text, from + 1, acc)
        end
    end
  end

  # A candidate counts when its area's check accepts it and it is not all zeros (R5). Regex.run leaves out an
  # unset group at the end, so only a CNPJ has the second entry in `group`.
  defp judge(text, from, len, group) do
    {type, area} = if group == [], do: {"cpf", Cpf}, else: {"cnpj", Cnpj}
    candidate = binary_part(text, from, len)
    value = area.parse!(candidate)

    if area.valid?(value) and String.trim_leading(value, "0") != "",
      do: {:ok, {type, value, from, from + len}},
      else: :error
  end

  # Byte offsets to code points, in one forward pass: each part of the text is counted once (R7).
  defp positions(text, [{type, value, from, to} | rest], byte, point) do
    start = point + code_points(binary_part(text, byte, from - byte))
    stop = start + code_points(binary_part(text, from, to - from))
    [%Match{type: type, value: value, start: start, end: stop} | positions(text, rest, to, stop)]
  end

  defp positions(_text, [], _byte, _point), do: []

  defp hide(text, [{type, value, from, to} | rest], at) do
    [binary_part(text, at, from - at), replacement(type, value) | hide(text, rest, to)]
  end

  defp hide(text, [], at), do: [binary_part(text, at, byte_size(text) - at)]

  defp replacement("cpf", value), do: Cpf.format!(value, obfuscate: true)
  defp replacement("cnpj", _value), do: "**.***.***/****-**"

  defp code_points(text) do
    for <<_char::utf8 <- text>>, reduce: 0 do
      count -> count + 1
    end
  end
end
