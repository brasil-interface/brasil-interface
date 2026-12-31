defmodule BrasilInterface.IbsCbsTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.Error
  alias BrasilInterface.IbsCbs
  alias BrasilInterface.Registry

  test "effective_rate applies reduction and HALF_EVEN rounding" do
    assert IbsCbs.effective_rate(9000, 0) == {:ok, 9000}
    assert IbsCbs.effective_rate(9000, 600_000) == {:ok, 3600}
    assert IbsCbs.effective_rate(3, 500_000) == {:ok, 2}
    assert IbsCbs.effective_rate(5, 500_000) == {:ok, 2}
    assert IbsCbs.effective_rate(9000, 1_000_000) == {:ok, 0}
    assert IbsCbs.effective_rate(1_000_000, 0) == {:ok, 1_000_000}
    assert IbsCbs.effective_rate!(9000, 600_000) == 3600
  end

  test "effective_rate rejects out-of-range and non-integer inputs" do
    for {nominal, reduction} <- [
          {-1, 0},
          {1_000_001, 0},
          {0, -1},
          {0, 1_000_001},
          {9000.0, 0},
          {"9000", 0}
        ] do
      assert {:error,
              %Error{kind: :invalid_input, function: "ibsCbs.effectiveRate", rule: "ibsCbs.R1"}} =
               IbsCbs.effective_rate(nominal, reduction)
    end

    assert_raise Error, fn -> IbsCbs.effective_rate!(-1, 0) end
  end

  test "calculate computes taxes and totals without overflow" do
    input_a = %IbsCbs.Input{
      base_cents: 100_000,
      cbs_rate: 9000,
      ibs_uf_rate: 1000,
      ibs_mun_rate: 0,
      reduction_rate: 0
    }

    assert IbsCbs.calculate(input_a) ==
             {:ok,
              %IbsCbs.Result{
                cbs_cents: 900,
                ibs_uf_cents: 100,
                ibs_mun_cents: 0,
                ibs_total_cents: 100,
                total_cents: 1000
              }}

    input_b = %IbsCbs.Input{
      base_cents: 100_000,
      cbs_rate: 88_000,
      ibs_uf_rate: 110_000,
      ibs_mun_rate: 67_000,
      reduction_rate: 600_000
    }

    assert IbsCbs.calculate!(input_b) ==
             %IbsCbs.Result{
               cbs_cents: 3520,
               ibs_uf_cents: 4400,
               ibs_mun_cents: 2680,
               ibs_total_cents: 7080,
               total_cents: 10_600
             }

    input_large = %IbsCbs.Input{
      base_cents: 10_000_000_000_000,
      cbs_rate: 9000,
      ibs_uf_rate: 1000,
      ibs_mun_rate: 0,
      reduction_rate: 0
    }

    assert IbsCbs.calculate(input_large) ==
             {:ok,
              %IbsCbs.Result{
                cbs_cents: 90_000_000_000,
                ibs_uf_cents: 10_000_000_000,
                ibs_mun_cents: 0,
                ibs_total_cents: 10_000_000_000,
                total_cents: 100_000_000_000
              }}
  end

  test "calculate rejects out-of-range and non-integer inputs" do
    for {base, cbs, uf, mun, red} <- [
          {-1, 9000, 1000, 0, 0},
          {100_000, -1, 1000, 0, 0},
          {100_000, 9000, 1_000_001, 0, 0},
          {100_000, 9000, 1000, -1, 0},
          {100_000, 9000, 1000, 0, 1_000_001},
          {100_000.0, 9000, 1000, 0, 0}
        ] do
      input = %IbsCbs.Input{
        base_cents: base,
        cbs_rate: cbs,
        ibs_uf_rate: uf,
        ibs_mun_rate: mun,
        reduction_rate: red
      }

      assert {:error,
              %Error{kind: :invalid_input, function: "ibsCbs.calculate", rule: "ibsCbs.R1"}} =
               IbsCbs.calculate(input)
    end

    assert_raise Error, fn ->
      IbsCbs.calculate!(%IbsCbs.Input{
        base_cents: -1,
        cbs_rate: 9000,
        ibs_uf_rate: 1000,
        ibs_mun_rate: 0,
        reduction_rate: 0
      })
    end

    assert {:error,
            %Error{
              kind: :invalid_argument,
              function: "ibsCbs.calculate",
              rule: "C-OPT-1",
              field: "fields"
            }} = IbsCbs.calculate("bad")
  end

  test "registry dispatches ibsCbs functions" do
    assert {:ok, {eff_call, 2, []}} = Registry.fetch("ibsCbs.effectiveRate")
    assert eff_call.([9000, 600_000], []) == IbsCbs.effective_rate(9000, 600_000)

    assert {:ok, {calc_call, 1, []}} = Registry.fetch("ibsCbs.calculate")

    assert calc_call.(
             [
               %{
                 "baseCents" => 100_000,
                 "cbsRate" => 9000,
                 "ibsUfRate" => 1000,
                 "ibsMunRate" => 0,
                 "reductionRate" => 0
               }
             ],
             []
           ) ==
             IbsCbs.calculate(%IbsCbs.Input{
               base_cents: 100_000,
               cbs_rate: 9000,
               ibs_uf_rate: 1000,
               ibs_mun_rate: 0,
               reduction_rate: 0
             })
  end
end
