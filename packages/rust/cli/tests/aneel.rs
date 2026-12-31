//! The aneel CLI record validation errors: bad records and fields attribute to `query` / `aneel.R4`.

use std::error::Error;
use std::process::Command;

use brasili::call::{Failure, Request};
use serde_json::{Map, Value, json};

type TestResult = Result<(), Box<dyn Error>>;

#[test]
fn search_datasets_record_errors_name_query_and_rule_r4() -> TestResult {
    let empty = Map::new();
    for (raw, val, want_field, want_rule) in [
        ("bad", json!("bad"), "query", "aneel.R4"),
        ("{}", json!({}), "query", "aneel.R4"),
        (r#"{"query":1}"#, json!({"query": 1}), "query", "aneel.R4"),
        (r#"{"extra":1}"#, json!({"extra": 1}), "extra", "C-OPT-1"),
        (
            r#"{"query":"ok","page":2.5}"#,
            json!({"query": "ok", "page": 2.5}),
            "page",
            "aneel.R1",
        ),
        (
            r#"{"query":"ok","page":"2"}"#,
            json!({"query": "ok", "page": "2"}),
            "page",
            "aneel.R1",
        ),
    ] {
        let output = Command::new(env!("CARGO_BIN_EXE_brasili"))
            .args(["aneel", "search-datasets", raw, "--json"])
            .output()?;
        assert_eq!(output.status.code(), Some(1), "{raw}");
        let value: Value = serde_json::from_slice(&output.stdout)?;
        assert_eq!(
            value.pointer("/error/rule").and_then(Value::as_str),
            Some(want_rule),
            "{raw}"
        );
        let args = [val];
        let req = Request {
            id: "aneel.searchDatasets",
            args: &args,
            options: &empty,
        };
        let Err(Failure::Request { field, rule, .. }) = brasili::generated::call(&req) else {
            return Err(format!("expected Failure::Request for {raw}").into());
        };
        assert_eq!(field.as_deref(), Some(want_field), "{raw}");
        assert_eq!(rule, want_rule, "{raw}");
    }
    Ok(())
}
