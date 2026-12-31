//! CLI dispatch tests for `nfseDps.buildId` record fields.

use brasili::call::{self, Failure, Request};
use serde_json::{Map, json};

#[test]
fn nfse_dps_build_id_rejects_bad_record_fields() {
    let options = Map::new();
    let cases = [
        json!("not-an-object"),
        json!({"extra": "1"}),
        json!({}),
        json!({"municipalityCode": "3550308"}),
        json!({"municipalityCode": "3550308", "inscType": "2"}),
        json!({"municipalityCode": "3550308", "inscType": "2", "insc": "47300005000101"}),
        json!({"municipalityCode": "3550308", "inscType": "2", "insc": "47300005000101", "series": "1"}),
    ];
    for arg in cases {
        let args = [arg];
        let res = call::run(&Request {
            id: "nfseDps.buildId",
            args: &args,
            options: &options,
        });
        assert!(matches!(res, Err(Failure::Request { .. })));
    }
}
