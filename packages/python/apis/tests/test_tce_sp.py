# Copyright 2023-2026 Pietro Bondioli
"""Unit tests for tce_sp validation and _json.record edge cases."""

import pytest

from brasil_interface_apis import tce_sp
from brasil_interface_apis._json import record
from brasil_interface_apis.errors import ApiErrorKind, BrasilInterfaceApiError


def test_query_validation_refuses_bad_fields_before_request() -> None:
    """Reject bad municipality, year and month values before any request."""
    bad_queries = [
        (tce_sp.RevenueQuery(municipality=123, year=2024, month=1), "municipality"),  # type: ignore[arg-type]
        (tce_sp.RevenueQuery(municipality="a" * 257, year=2024, month=1), "municipality"),
        (tce_sp.RevenueQuery(municipality="alfa/beta", year=2024, month=1), "municipality"),
        (tce_sp.RevenueQuery(municipality="alfa", year=True, month=1), "year"),
        (tce_sp.RevenueQuery(municipality="alfa", year=2101, month=1), "year"),
        (tce_sp.RevenueQuery(municipality="alfa", year=2024, month=13), "month"),
    ]
    for query, field in bad_queries:
        with pytest.raises(BrasilInterfaceApiError) as exc:
            tce_sp.list_revenues(query)
        assert exc.value.kind == ApiErrorKind.INVALID_ARGUMENT
        assert exc.value.field == field
        assert exc.value.rule == "tceSp.R2"


@pytest.mark.parametrize(
    ("given", "field", "rule"),
    [
        ("nope", "query", "tceSp.R2"),
        ({"extra": 1}, "extra", "C-OPT-1"),
        ({"municipality": 1, "year": 2024, "month": 1}, "municipality", "tceSp.R2"),
        ({"municipality": "alfa", "year": True, "month": 1}, "year", "tceSp.R2"),
        ({"municipality": "alfa", "year": 2024}, "month", "tceSp.R2"),
    ],
)
def test_json_query_is_refused_before_request(given: object, field: str, rule: str) -> None:
    """Refuse a non-object, unknown, mistyped or missing field of a JSON query."""
    fn = "tceSp.listRevenues"
    with pytest.raises(BrasilInterfaceApiError) as exc:
        tce_sp.list_revenues(record(fn, tce_sp.RevenueQuery, given))
    assert (exc.value.field, exc.value.rule) == (field, rule)
