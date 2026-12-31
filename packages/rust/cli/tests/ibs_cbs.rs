//! CLI dispatch tests for `ibsCbs.calculate` record fields.

use brasili::call::{self, Failure, Request};
use serde_json::{Map, json};

#[test]
fn ibs_cbs_calculate_rejects_bad_record_fields() {
    let options = Map::new();
    let cases = [
        json!("not-an-object"),
        json!({"extra": 1}),
        json!({}),
        json!({"baseCents": "x", "cbsRate": 0, "ibsUfRate": 0, "ibsMunRate": 0, "reductionRate": 0}),
        json!({"baseCents": 100}),
        json!({"baseCents": 100, "cbsRate": 0}),
        json!({"baseCents": 100, "cbsRate": 0, "ibsUfRate": 0}),
        json!({"baseCents": 100, "cbsRate": 0, "ibsUfRate": 0, "ibsMunRate": 0}),
    ];
    for arg in cases {
        let args = [arg];
        let res = call::run(&Request {
            id: "ibsCbs.calculate",
            args: &args,
            options: &options,
        });
        assert!(matches!(res, Err(Failure::Request { .. })));
    }
}
