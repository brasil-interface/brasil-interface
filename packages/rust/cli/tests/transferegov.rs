//! Dispatch validation for `transferegov.listActionPlans` record fields.

use brasili::call::{self, Request};
use serde_json::{Map, json};

#[test]
fn transferegov_query_field_errors() {
    let options = Map::new();
    for bad in [
        json!("nope"),
        json!({ "unknown": 1 }),
        json!({ "year": "2024" }),
        json!({ "beneficiaryCnpj": 123 }),
        json!({ "page": "1" }),
    ] {
        let args = [bad];
        let request = Request {
            id: "transferegov.listActionPlans",
            args: &args,
            options: &options,
        };
        assert!(call::run(&request).is_err());
    }
}

#[test]
fn a_relative_base_url_is_refused_by_the_library() {
    let options = Map::from_iter([("baseUrl".to_owned(), json!("/relative"))]);
    let request = Request {
        id: "bcbRates.listDailyPeriods",
        args: &[],
        options: &options,
    };
    assert!(call::run(&request).is_err());
}
