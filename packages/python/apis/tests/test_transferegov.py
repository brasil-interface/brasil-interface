# Copyright 2023-2026 Pietro Bondioli
"""Unit tests for transferegov.list_action_plans validation branches."""

import pytest

from brasil_interface_apis.errors import ApiErrorKind, BrasilInterfaceApiError
from brasil_interface_apis.transferegov import ActionPlanQuery, list_action_plans


@pytest.mark.parametrize(
    ("query", "field"),
    [
        (None, "query"),
        ({}, "query"),
        (ActionPlanQuery(year="2024"), "year"),  # type: ignore[arg-type]
        (ActionPlanQuery(year=True), "year"),
        (ActionPlanQuery(year=2024.5), "year"),  # type: ignore[arg-type]
        (ActionPlanQuery(year=2019), "year"),
        (ActionPlanQuery(year=10000), "year"),
        (ActionPlanQuery(beneficiary_cnpj=123), "beneficiaryCnpj"),  # type: ignore[arg-type]
        (ActionPlanQuery(beneficiary_cnpj="x" * 257), "beneficiaryCnpj"),
        (ActionPlanQuery(beneficiary_cnpj="12\ud80034"), "beneficiaryCnpj"),
        (ActionPlanQuery(beneficiary_cnpj="123"), "beneficiaryCnpj"),
        (ActionPlanQuery(page=0), "page"),
        (ActionPlanQuery(page=1_000_001), "page"),
    ],
)
def test_bad_query_raises_invalid_argument(query: object, field: str) -> None:
    """Reject bad query objects and out-of-range or wrong-typed fields."""
    with pytest.raises(BrasilInterfaceApiError) as caught:
        list_action_plans(query)  # type: ignore[arg-type]
    assert caught.value.kind == ApiErrorKind.INVALID_ARGUMENT
    assert caught.value.field == field
    assert caught.value.rule == "transferegov.R1"


def test_whole_float_query_fields_are_accepted() -> None:
    """Accept whole-valued floats for year before validating later fields."""
    with pytest.raises(BrasilInterfaceApiError) as caught:
        list_action_plans(ActionPlanQuery(year=2024.0, page=0))  # type: ignore[arg-type]
    assert caught.value.kind == ApiErrorKind.INVALID_ARGUMENT
    assert caught.value.field == "page"
