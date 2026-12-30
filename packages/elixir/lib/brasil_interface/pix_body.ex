# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.PixBody do
  @moduledoc false
  # Reads the JSON bodies of the Pix notifications with the standard library's reader, which follows RFC 8259: no NaN,
  # comments or trailing commas, one value only. Every wrong shape is invalid_input under the reader's rule, unless the
  # call names another. A repeated key keeps its first value, which the spec leaves to each language.

  alias BrasilInterface.Error

  @amount ~r/\A[0-9]{1,10}\.[0-9]{2}\z/
  @max_code_points 1_000_000

  @enforce_keys [:function, :rule]
  defstruct [:function, :rule]

  @typedoc "A reader of one function, with the rule that a wrong body breaks."
  @type t :: %__MODULE__{function: String.t(), rule: String.t()}

  @doc "A reader of `function` whose wrong bodies break `rule`."
  @spec new(String.t(), String.t()) :: t()
  def new(function, rule), do: %__MODULE__{function: function, rule: rule}

  @doc """
  The object at the top of `body`. Text that is not JSON, or another top value, is invalid, and so is a body of more
  than 1,000,000 code points, counted before it is parsed (the cap of the body, TS pixBody.ts).
  """
  @spec parse(t(), term()) :: {:ok, map()} | {:error, Error.t()}
  def parse(read, body) when is_binary(body) do
    if too_long?(body),
      do: {:error, bad(read, "body")},
      else: decode(read, body)
  end

  def parse(read, _body), do: {:error, bad(read, "body")}

  defp decode(read, body) do
    case JSON.decode(body) do
      {:ok, value} -> object(read, value, "body")
      {:error, _reason} -> {:error, bad(read, "body")}
    end
  end

  # Bytes are at least as many as code points, so a short body needs no count.
  defp too_long?(body) do
    byte_size(body) > @max_code_points and length(String.codepoints(body)) > @max_code_points
  end

  @doc "The value as an object. A list, a text or a number is not one."
  @spec object(t(), term(), String.t()) :: {:ok, map()} | {:error, Error.t()}
  def object(_read, value, _what) when is_map(value), do: {:ok, value}
  def object(read, _value, what), do: {:error, bad(read, what)}

  @doc "The object under `name`, or an empty one when the field is absent or null."
  @spec child(t(), map(), String.t()) :: {:ok, map()} | {:error, Error.t()}
  def child(read, node, name) do
    case Map.get(node, name) do
      nil -> {:ok, %{}}
      value -> object(read, value, name)
    end
  end

  @doc """
  The objects of the list under `name`, in order, or nil when the list is absent. A value that is not a list breaks
  `rule`, and so does an item that is not an object.
  """
  @spec optional_list(t(), map(), String.t(), String.t() | nil) ::
          {:ok, [map()] | nil} | {:error, Error.t()}
  def optional_list(read, node, name, rule \\ nil) do
    case Map.get(node, name) do
      nil -> {:ok, nil}
      items when is_list(items) -> each(items, &object(read, &1, name))
      _other -> {:error, bad(read, name, rule)}
    end
  end

  @doc "Like `optional_list/4`, but the list must be there. An absent one breaks `rule`."
  @spec list(t(), map(), String.t(), String.t()) :: {:ok, [map()]} | {:error, Error.t()}
  def list(read, node, name, rule) do
    case optional_list(read, node, name, rule) do
      {:ok, nil} -> {:error, bad(read, name, rule)}
      result -> result
    end
  end

  @doc "The text under `name`. It is nil when the field is absent or null, and invalid when it is empty or not text."
  @spec optional(t(), map(), String.t()) :: {:ok, String.t() | nil} | {:error, Error.t()}
  def optional(read, node, name) do
    case Map.get(node, name) do
      nil -> {:ok, nil}
      "" -> {:error, bad(read, name)}
      value when is_binary(value) -> {:ok, value}
      _other -> {:error, bad(read, name)}
    end
  end

  @doc "The text under `name`, which must be there."
  @spec text(t(), map(), String.t()) :: {:ok, String.t()} | {:error, Error.t()}
  def text(read, node, name) do
    case optional(read, node, name) do
      {:ok, nil} -> {:error, bad(read, name)}
      result -> result
    end
  end

  @doc "The amount under `name`, in reais as it comes: 1 to 10 digits, a point and two places. It must be there."
  @spec amount(t(), map(), String.t()) :: {:ok, String.t()} | {:error, Error.t()}
  def amount(read, node, name) do
    with {:ok, value} <- text(read, node, name), do: check_amount(read, name, value)
  end

  @doc "Like `amount/3`, but an absent amount is nil."
  @spec optional_amount(t(), map(), String.t()) :: {:ok, String.t() | nil} | {:error, Error.t()}
  def optional_amount(read, node, name) do
    with {:ok, value} <- optional(read, node, name) do
      if value, do: check_amount(read, name, value), else: {:ok, nil}
    end
  end

  @doc "Maps `fun` over `items` in order. The first error stops it and is the result."
  @spec each([term()], (term() -> {:ok, term()} | {:error, Error.t()})) ::
          {:ok, [term()]} | {:error, Error.t()}
  def each(items, fun) do
    result =
      Enum.reduce_while(items, {:ok, []}, fn item, {:ok, done} ->
        case fun.(item) do
          {:ok, value} -> {:cont, {:ok, [value | done]}}
          error -> {:halt, error}
        end
      end)

    case result do
      {:ok, done} -> {:ok, Enum.reverse(done)}
      error -> error
    end
  end

  defp check_amount(read, name, value) do
    if Regex.match?(@amount, value), do: {:ok, value}, else: {:error, bad(read, name)}
  end

  @doc "The invalid_input error for `what` in the body, under `rule` or else the reader's own rule."
  @spec bad(t(), String.t(), String.t() | nil) :: Error.t()
  def bad(%__MODULE__{function: function, rule: rule}, what, own \\ nil) do
    Error.new(:invalid_input, function, "#{function}: bad #{what}", own || rule)
  end
end
