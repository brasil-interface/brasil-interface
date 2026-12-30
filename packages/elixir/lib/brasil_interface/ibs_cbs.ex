# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.IbsCbs do
  @moduledoc """
  Regular-regime CBS and IBS calculation per LC 214/2025 with HALF_EVEN rounding (ibsCbs.R1 to ibsCbs.R3).
  """

  alias BrasilInterface.Error

  @scale 1_000_000
  @max_rate 1_000_000

  defmodule Input do
    @moduledoc "Input fields for `BrasilInterface.IbsCbs.calculate/1` (ibsCbs.R1)."
    @enforce_keys [:base_cents, :cbs_rate, :ibs_uf_rate, :ibs_mun_rate, :reduction_rate]
    defstruct [:base_cents, :cbs_rate, :ibs_uf_rate, :ibs_mun_rate, :reduction_rate]

    @type t :: %__MODULE__{
            base_cents: integer() | nil,
            cbs_rate: integer() | nil,
            ibs_uf_rate: integer() | nil,
            ibs_mun_rate: integer() | nil,
            reduction_rate: integer() | nil
          }
  end

  defmodule Result do
    @moduledoc "Result of `BrasilInterface.IbsCbs.calculate/1` (ibsCbs.R3)."
    @enforce_keys [:cbs_cents, :ibs_uf_cents, :ibs_mun_cents, :ibs_total_cents, :total_cents]
    defstruct [:cbs_cents, :ibs_uf_cents, :ibs_mun_cents, :ibs_total_cents, :total_cents]

    @type t :: %__MODULE__{
            cbs_cents: non_neg_integer(),
            ibs_uf_cents: non_neg_integer(),
            ibs_mun_cents: non_neg_integer(),
            ibs_total_cents: non_neg_integer(),
            total_cents: non_neg_integer()
          }
  end

  @doc """
  Computes the effective rate after reduction in 1/10000 of a percent with HALF_EVEN rounding
  (ibsCbs.R1, ibsCbs.R2).
  """
  @spec effective_rate(term(), term()) :: {:ok, non_neg_integer()} | {:error, Error.t()}
  def effective_rate(nominal_rate, reduction_rate) do
    if valid_rate?(nominal_rate) and valid_rate?(reduction_rate) do
      {:ok, mul_div_half_even(nominal_rate, @scale - reduction_rate)}
    else
      {:error,
       Error.new(
         :invalid_input,
         "ibsCbs.effectiveRate",
         "rates must be integers between 0 and 1000000",
         "ibsCbs.R1"
       )}
    end
  end

  @doc "Like `effective_rate/2`, raising on error."
  @spec effective_rate!(term(), term()) :: non_neg_integer()
  def effective_rate!(nominal_rate, reduction_rate) do
    nominal_rate
    |> effective_rate(reduction_rate)
    |> Error.unwrap!()
  end

  @doc """
  Computes regular-regime CBS and IBS (UF + Municipal) amounts in cents with HALF_EVEN rounding
  (ibsCbs.R1 to ibsCbs.R3).
  """
  @spec calculate(term()) :: {:ok, Result.t()} | {:error, Error.t()}
  def calculate(%Input{
        base_cents: base_cents,
        cbs_rate: cbs_rate,
        ibs_uf_rate: ibs_uf_rate,
        ibs_mun_rate: ibs_mun_rate,
        reduction_rate: reduction_rate
      }) do
    valid =
      valid_base?(base_cents) and
        valid_rate?(cbs_rate) and
        valid_rate?(ibs_uf_rate) and
        valid_rate?(ibs_mun_rate) and
        valid_rate?(reduction_rate)

    if valid do
      cbs_eff = mul_div_half_even(cbs_rate, @scale - reduction_rate)
      ibs_uf_eff = mul_div_half_even(ibs_uf_rate, @scale - reduction_rate)
      ibs_mun_eff = mul_div_half_even(ibs_mun_rate, @scale - reduction_rate)

      cbs_cents = mul_div_half_even(base_cents, cbs_eff)
      ibs_uf_cents = mul_div_half_even(base_cents, ibs_uf_eff)
      ibs_mun_cents = mul_div_half_even(base_cents, ibs_mun_eff)
      ibs_total_cents = ibs_uf_cents + ibs_mun_cents
      total_cents = cbs_cents + ibs_total_cents

      {:ok,
       %Result{
         cbs_cents: cbs_cents,
         ibs_uf_cents: ibs_uf_cents,
         ibs_mun_cents: ibs_mun_cents,
         ibs_total_cents: ibs_total_cents,
         total_cents: total_cents
       }}
    else
      {:error,
       Error.new(
         :invalid_input,
         "ibsCbs.calculate",
         "baseCents must be >= 0 and rates must be integers between 0 and 1000000",
         "ibsCbs.R1"
       )}
    end
  end

  def calculate(_other) do
    {:error,
     Error.bad_argument(
       "ibsCbs.calculate",
       "fields",
       "C-OPT-1",
       "fields must be an IbsCbs.Input"
     )}
  end

  @doc "Like `calculate/1`, raising on error."
  @spec calculate!(term()) :: Result.t()
  def calculate!(fields) do
    fields
    |> calculate()
    |> Error.unwrap!()
  end

  defp valid_rate?(value), do: is_integer(value) and value >= 0 and value <= @max_rate
  defp valid_base?(value), do: is_integer(value) and value >= 0

  defp mul_div_half_even(a, b) do
    product = a * b
    q = div(product, @scale)
    r = rem(product, @scale)
    twice = r * 2

    if twice > @scale or (twice == @scale and rem(q, 2) != 0) do
      q + 1
    else
      q
    end
  end
end
