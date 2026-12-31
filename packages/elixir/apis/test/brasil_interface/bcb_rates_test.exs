# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.BcbRatesTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.Apis.Wire
  alias BrasilInterface.BcbRates
  alias BrasilInterface.BcbRates.DailyRatePage
  alias BrasilInterface.BcbRates.DailyRatesQuery
  alias BrasilInterface.BcbRates.HomeLoanRatePage
  alias BrasilInterface.BcbRates.HomeLoanRatesQuery

  test "rejects invalid home-loan and daily queries before any request" do
    for q <- [
          "nope",
          %HomeLoanRatesQuery{year_month: nil},
          %HomeLoanRatesQuery{year_month: "   "},
          %HomeLoanRatesQuery{year_month: "2026-13"},
          %HomeLoanRatesQuery{year_month: String.duplicate("x", 257)},
          %HomeLoanRatesQuery{year_month: "2026-10", modality: "   "},
          %HomeLoanRatesQuery{year_month: "2026-10", page: 0},
          %HomeLoanRatesQuery{year_month: "2026-10", page: 10_000_001}
        ] do
      assert {:error, _error} = BcbRates.list_home_loan_rates(q)
      assert_raise BrasilInterface.Apis.Error, fn -> BcbRates.list_home_loan_rates!(q) end
    end

    for q <- [
          "nope",
          %DailyRatesQuery{start_date: "not-date"},
          %DailyRatesQuery{start_date: "2026-02-30"},
          %DailyRatesQuery{start_date: "2026-12-01", segment: "   "},
          %DailyRatesQuery{start_date: "2026-12-01", modality: "   "},
          %DailyRatesQuery{start_date: "2026-12-01", page: 0}
        ] do
      assert {:error, _error} = BcbRates.list_daily_rates(q)
      assert_raise BrasilInterface.Apis.Error, fn -> BcbRates.list_daily_rates!(q) end
    end

    assert_raise BrasilInterface.Apis.Error, fn -> BcbRates.list_daily_periods!(timeout: 0) end
  end

  test "maps bad row shapes to upstream" do
    bad_home = %{
      "value" => [
        %{
          "anoMes" => "2026-10",
          "Mes" => "Out-2026",
          "Modalidade" => "M",
          "Posicao" => {:number, "-1"},
          "InstituicaoFinanceira" => "B",
          "cnpj8" => "00000001",
          "TaxaJurosAoMes" => {:number, "0.95"},
          "TaxaJurosAoAno" => {:number, "12"}
        }
      ]
    }

    assert_raise BrasilInterface.Apis.Error, fn ->
      HomeLoanRatePage.from_body("bcbRates.listHomeLoanRates", bad_home)
    end

    bad_daily = %{
      "value" => [
        %{
          "InicioPeriodo" => "2026-12-01",
          "FimPeriodo" => "2026-12-07",
          "Segmento" => "PESSOA FÍSICA",
          "Modalidade" => "Cheque",
          "Posicao" => {:number, "-1"},
          "InstituicaoFinanceira" => "B",
          "cnpj8" => "00000001",
          "TaxaJurosAoMes" => {:number, "2.5"},
          "TaxaJurosAoAno" => {:number, "34.49"}
        }
      ]
    }

    assert_raise BrasilInterface.Apis.Error, fn ->
      DailyRatePage.from_body("bcbRates.listDailyRates", bad_daily)
    end

    assert {:error, _error} = BcbRates.list_daily_periods(base_url: "ftp://bad")

    assert_raise BrasilInterface.Apis.Error, fn ->
      BcbRates.list_daily_periods!(base_url: "ftp://bad")
    end

    assert Wire.record("f", HomeLoanRatesQuery, "nope") == "nope"
  end
end
