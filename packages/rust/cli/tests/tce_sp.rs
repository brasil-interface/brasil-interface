//! CLI/eval tests covering `tceSp` record argument parsing (`Fields::required_int`).

use brasili::call::{Failure, Request, run};
use serde_json::{Map, json};

#[test]
fn tce_sp_required_int_errors() {
    let options = Map::new();
    for (args, expected_field) in [
        (vec![json!({"year": 2024, "month": 1})], "municipality"),
        (vec![json!({"municipality": "alfa", "month": 1})], "year"),
        (
            vec![json!({"municipality": "alfa", "year": 2024.5, "month": 1})],
            "year",
        ),
        (
            vec![json!({"municipality": "alfa", "year": 2024, "month": "1"})],
            "month",
        ),
    ] {
        let req = Request {
            id: "tceSp.listRevenues",
            args: &args,
            options: &options,
        };
        let Some(failure) = run(&req).err() else {
            panic!("expected error");
        };
        let Failure::Request { field, rule, .. } = &failure else {
            panic!("expected Failure::Request, got {failure:?}");
        };
        assert_eq!(field.as_deref(), Some(expected_field));
        assert_eq!(*rule, "tceSp.R2");
        let body = failure.to_json();
        let error = body.get("error");
        assert_eq!(
            error.and_then(|e| e.get("kind")).and_then(|v| v.as_str()),
            Some("invalid_argument")
        );
        assert_eq!(
            error.and_then(|e| e.get("rule")).and_then(|v| v.as_str()),
            Some("tceSp.R2")
        );
    }
}
