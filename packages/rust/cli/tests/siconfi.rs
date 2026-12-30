//! CLI dispatch tests for SICONFI query records, field check order, and enum branches.

use std::error::Error;

use brasili::call::{self, Failure, Request};
use serde_json::{Map, Value, json};

type TestResult = Result<(), Box<dyn Error>>;

fn assert_refused(id: &str, cases: &[(Value, &str)]) {
    let options = Map::new();
    for (body, want) in cases {
        let args = [body.clone()];
        let err = call::run(&Request {
            id,
            args: &args,
            options: &options,
        });
        assert!(matches!(
            err,
            Err(Failure::Request {
                field: Some(ref f),
                ..
            }) if f == want
        ));
    }
}

#[test]
fn siconfi_rreo_accepts_simplified_statement_type() -> TestResult {
    let options = json!({ "baseUrl": "ftp://bad" })
        .as_object()
        .cloned()
        .ok_or("options")?;
    let args =
        [json!({ "year": 2024, "period": 1, "entityCode": 35, "statementType": "simplified" })];
    let err = call::run(&Request {
        id: "siconfi.getRreo",
        args: &args,
        options: &options,
    });
    assert!(matches!(
        err,
        Err(Failure::Library {
            kind: "invalid_argument",
            ..
        })
    ));
    Ok(())
}

#[test]
fn siconfi_query_validates_fields_in_contract_order() {
    assert_refused(
        "siconfi.getRreo",
        &[(
            json!({ "year": "bad", "period": 1, "entityCode": 35, "statementType": "nope" }),
            "year",
        )],
    );
    assert_refused(
        "siconfi.getRgf",
        &[(
            json!({ "year": "bad", "period": 1, "entityCode": 35, "power": "E", "periodicity": "nope" }),
            "year",
        )],
    );
}

#[test]
fn siconfi_query_covers_every_error_and_default_branch() {
    assert_refused(
        "siconfi.getRreo",
        &[
            (
                json!({ "year": 2024, "period": 1, "entityCode": 35, "extra": 1 }),
                "extra",
            ),
            (json!({ "period": 1, "entityCode": 35 }), "year"),
            (
                json!({ "year": 2024, "period": "bad", "entityCode": 35 }),
                "period",
            ),
            (
                json!({ "year": 2024, "period": 1, "entityCode": "bad" }),
                "entityCode",
            ),
            (
                json!({ "year": 2024, "period": 1, "entityCode": 35, "statementType": 1 }),
                "statementType",
            ),
            (
                json!({ "year": 2024, "period": 1, "entityCode": 35, "statementType": "nope" }),
                "statementType",
            ),
            (
                json!({ "year": 2024, "period": 1, "entityCode": 35, "annex": 1 }),
                "annex",
            ),
        ],
    );
    assert_refused(
        "siconfi.getRgf",
        &[
            (
                json!({ "year": 2024, "period": 1, "entityCode": 35, "power": "E", "extra": 1 }),
                "extra",
            ),
            (
                json!({ "year": 2024, "period": "bad", "entityCode": 35, "power": "E" }),
                "period",
            ),
            (
                json!({ "year": 2024, "period": 1, "entityCode": "bad", "power": "E" }),
                "entityCode",
            ),
            (
                json!({ "year": 2024, "period": 1, "entityCode": 35, "power": 1 }),
                "power",
            ),
            (
                json!({ "year": 2024, "period": 1, "entityCode": 35, "power": "E", "periodicity": 1 }),
                "periodicity",
            ),
            (
                json!({ "year": 2024, "period": 1, "entityCode": 35, "power": "E", "periodicity": "nope" }),
                "periodicity",
            ),
            (
                json!({ "year": 2024, "period": 1, "entityCode": 35, "power": "E", "statementType": 1 }),
                "statementType",
            ),
            (
                json!({ "year": 2024, "period": 1, "entityCode": 35, "power": "E", "statementType": "nope" }),
                "statementType",
            ),
            (
                json!({ "year": 2024, "period": 1, "entityCode": 35, "power": "E", "annex": 1 }),
                "annex",
            ),
        ],
    );
}

#[test]
fn siconfi_dca_and_defaults_cover_remaining_branches() {
    assert_refused(
        "siconfi.getDca",
        &[
            (
                json!({ "year": 2023, "entityCode": 35, "extra": 1 }),
                "extra",
            ),
            (json!({ "year": "bad", "entityCode": 35 }), "year"),
            (json!({ "year": 2023, "entityCode": "bad" }), "entityCode"),
            (
                json!({ "year": 2023, "entityCode": 35, "annex": 1 }),
                "annex",
            ),
        ],
    );
    let options = Map::new();
    for (id, body) in [
        (
            "siconfi.getRreo",
            json!({ "year": 0, "period": 1, "entityCode": 35, "statementType": "standard" }),
        ),
        (
            "siconfi.getRgf",
            json!({ "year": 0, "period": 1, "entityCode": 35, "power": "E", "periodicity": "quadrimestral", "statementType": "standard" }),
        ),
    ] {
        let args = [body];
        let err = call::run(&Request {
            id,
            args: &args,
            options: &options,
        });
        assert!(matches!(
            err,
            Err(Failure::Library {
                kind: "invalid_argument",
                ..
            })
        ));
    }
}
