# Copyright 2023-2026 Pietro Bondioli
"""Unit tests for bcbRates (home-loan monthly, daily rates, daily periods)."""

from __future__ import annotations

import json
from http.server import BaseHTTPRequestHandler, HTTPServer
from threading import Thread
from typing import Self, cast

import pytest

from brasil_interface_apis import _json, bcb_rates
from brasil_interface_apis.errors import ApiErrorKind, BrasilInterfaceApiError

PAGE_SIZE = 100
HOME_ROW = {
    "Mes": "Out-2026",
    "Modalidade": "Financiamento imobiliário com taxas de mercado - Prefixado",
    "Posicao": 1,
    "InstituicaoFinanceira": "BANCO EXEMPLO S.A.",
    "TaxaJurosAoMes": 0.95,
    "TaxaJurosAoAno": 12.02,
    "cnpj8": "00000001",
    "anoMes": "2026-10",
}
DAILY_ROW = {
    "InicioPeriodo": "2026-12-01",
    "FimPeriodo": "2026-12-07",
    "codigoSegmento": None,
    "Segmento": "PESSOA FÍSICA",
    "codigoModalidade": None,
    "Modalidade": "Cheque especial - Prefixado",
    "Posicao": 1,
    "InstituicaoFinanceira": "BANCO EXEMPLO S.A.",
    "TaxaJurosAoMes": 2.5,
    "TaxaJurosAoAno": 34.49,
    "cnpj8": "00000001",
}


class _Server:
    def __init__(self, status: int, body: object) -> None:
        self.status = status
        self.body = body
        self.paths: list[str] = []
        outer = self

        class Handler(BaseHTTPRequestHandler):
            def do_GET(self) -> None:
                outer.paths.append(self.path)
                payload = json.dumps(outer.body).encode()
                self.send_response(outer.status)
                self.send_header("content-type", "application/json")
                self.send_header("content-length", str(len(payload)))
                self.end_headers()
                self.wfile.write(payload)

        self.httpd = HTTPServer(("127.0.0.1", 0), Handler)
        self.url = f"http://127.0.0.1:{self.httpd.server_port}"
        self.thread = Thread(target=self.httpd.serve_forever, daemon=True)

    def __enter__(self) -> Self:
        self.thread.start()
        return self

    def __exit__(self, *_args: object) -> None:
        self.httpd.shutdown()
        self.httpd.server_close()


def _expect_home_error(query: object, kind: ApiErrorKind, field: str, rule: str) -> None:
    with pytest.raises(BrasilInterfaceApiError) as info:
        bcb_rates.list_home_loan_rates(cast("bcb_rates.HomeLoanRatesQuery", query))
    assert info.value.kind is kind
    assert info.value.field == field
    assert info.value.rule == rule


def _expect_daily_error(query: object, kind: ApiErrorKind, field: str, rule: str) -> None:
    with pytest.raises(BrasilInterfaceApiError) as info:
        bcb_rates.list_daily_rates(cast("bcb_rates.DailyRatesQuery", query))
    assert info.value.kind is kind
    assert info.value.field == field
    assert info.value.rule == rule


def test_query_validation() -> None:
    """Rejects bad query objects, yearMonth, startDate, segment, modality, and page."""
    assert (
        _json.record("bcbRates.listHomeLoanRates", bcb_rates.HomeLoanRatesQuery, "nope") == "nope"
    )
    hq = bcb_rates.HomeLoanRatesQuery
    _expect_home_error("nope", ApiErrorKind.INVALID_ARGUMENT, "query", "bcbRates.R1")
    _expect_home_error(hq(cast("str", 123)), ApiErrorKind.INVALID_INPUT, "yearMonth", "bcbRates.R1")
    _expect_home_error(hq("x" * 257), ApiErrorKind.INVALID_ARGUMENT, "yearMonth", "bcbRates.R1")
    _expect_home_error(hq("2026-\ud800"), ApiErrorKind.INVALID_INPUT, "yearMonth", "C-NORM-1")
    _expect_home_error(hq("   "), ApiErrorKind.INVALID_ARGUMENT, "yearMonth", "bcbRates.R1")
    _expect_home_error(hq("2026-13"), ApiErrorKind.INVALID_ARGUMENT, "yearMonth", "bcbRates.R1")
    _expect_home_error(
        hq("2026-10", modality="   "),
        ApiErrorKind.INVALID_ARGUMENT,
        "modality",
        "bcbRates.R2",
    )
    bad_bool: object = True
    _expect_home_error(
        hq("2026-10", page=cast("int", bad_bool)),
        ApiErrorKind.INVALID_ARGUMENT,
        "page",
        "bcbRates.R3",
    )
    _expect_home_error(
        hq("2026-10", page=cast("int", 1.5)),
        ApiErrorKind.INVALID_ARGUMENT,
        "page",
        "bcbRates.R3",
    )
    _expect_home_error(hq("2026-10", page=0), ApiErrorKind.INVALID_ARGUMENT, "page", "bcbRates.R3")
    _expect_home_error(
        hq("2026-10", page=10_000_001),
        ApiErrorKind.INVALID_ARGUMENT,
        "page",
        "bcbRates.R3",
    )

    dq = bcb_rates.DailyRatesQuery
    _expect_daily_error("nope", ApiErrorKind.INVALID_ARGUMENT, "query", "bcbRates.R1")
    _expect_daily_error(dq("not-a-date"), ApiErrorKind.INVALID_ARGUMENT, "startDate", "bcbRates.R9")
    _expect_daily_error(dq("2026-02-30"), ApiErrorKind.INVALID_ARGUMENT, "startDate", "bcbRates.R9")
    _expect_daily_error(
        dq("2026-12-01", segment="   "),
        ApiErrorKind.INVALID_ARGUMENT,
        "segment",
        "bcbRates.R9",
    )
    _expect_daily_error(
        dq("2026-12-01", modality="   "),
        ApiErrorKind.INVALID_ARGUMENT,
        "modality",
        "bcbRates.R2",
    )


def test_lists_home_loan_daily_and_periods() -> None:
    """Covers quote doubling, pagination, 101-row lookahead, periods, and HTTP 404."""
    with _Server(200, {"value": [HOME_ROW]}) as srv:
        page = bcb_rates.list_home_loan_rates(
            bcb_rates.HomeLoanRatesQuery("2026-10", modality="Banco's Test", page=2),
            base_url=srv.url,
        )
        assert not page.has_more
        assert page.items[0].rate_per_month == "0.95"
        assert "Banco%27%27s%20Test" in srv.paths[0]

    rows_101 = [{**DAILY_ROW, "Posicao": i + 1} for i in range(101)]
    with _Server(200, {"value": rows_101}) as srv:
        page = bcb_rates.list_daily_rates(
            bcb_rates.DailyRatesQuery(
                "2026-12-01",
                segment="PESSOA FÍSICA",
                modality="Cheque especial - Prefixado",
            ),
            base_url=srv.url,
        )
        assert page.has_more
        assert len(page.items) == PAGE_SIZE
        assert page.items[0].segment == "PESSOA FÍSICA"
        assert "InicioPeriodo%20eq%20%272026-12-01%27" in srv.paths[0]

    with _Server(
        200,
        {"value": [{"inicioPeriodo": "2026-12-08", "fimPeriodo": "2026-12-14"}]},
    ) as srv:
        periods = bcb_rates.list_daily_periods(base_url=srv.url)
        assert periods == [bcb_rates.DailyPeriod("2026-12-08", "2026-12-14")]

    with _Server(404, {}) as srv:
        with pytest.raises(BrasilInterfaceApiError) as info:
            bcb_rates.list_home_loan_rates(
                bcb_rates.HomeLoanRatesQuery("2026-10"),
                base_url=srv.url,
            )
        assert info.value.kind is ApiErrorKind.NOT_FOUND
        assert info.value.rule == "bcbRates.R6"
