//! CLI dispatch tests for `nfeCheck.check` and `nfeCheck.checkItem` record fields.

use brasili::call::{self, Failure, Request};
use serde_json::{Map, json};

#[test]
fn nfe_check_rejects_bad_record_fields() {
    let options = Map::new();
    let check_cases = [
        json!("not-an-object"),
        json!({"extra": 1}),
        json!({}),
        json!({"accessKey": "a"}),
        json!({"accessKey": "a", "issuerCnpj": "b"}),
        json!({"accessKey": "a", "issuerCnpj": "b", "recipientDocument": ""}),
        json!({"accessKey": "a", "issuerCnpj": "b", "recipientDocument": "", "productsTotalCents": "x"}),
        json!({"accessKey": "a", "issuerCnpj": "b", "recipientDocument": "", "productsTotalCents": 1}),
        json!({"accessKey": "a", "issuerCnpj": "b", "recipientDocument": "", "productsTotalCents": 1, "discountCents": 0}),
        json!({"accessKey": "a", "issuerCnpj": "b", "recipientDocument": "", "productsTotalCents": 1, "discountCents": 0, "icmsDesonCents": 0}),
        json!({"accessKey": "a", "issuerCnpj": "b", "recipientDocument": "", "productsTotalCents": 1, "discountCents": 0, "icmsDesonCents": 0, "additionsCents": 0}),
    ];
    for arg in check_cases {
        let args = [arg];
        let res = call::run(&Request {
            id: "nfeCheck.check",
            args: &args,
            options: &options,
        });
        assert!(matches!(res, Err(Failure::Request { .. })));
    }

    let item_cases = [
        json!("not-an-object"),
        json!({"extra": 1}),
        json!({}),
        json!({"ncmCode": "01012100"}),
        json!({"ncmCode": "01012100", "cfopCode": "5102"}),
        json!({"ncmCode": "01012100", "cfopCode": "5102", "taxSituation": "000"}),
        json!({"ncmCode": "01012100", "cfopCode": "5102", "taxSituation": "000", "quantity": "1"}),
        json!({"ncmCode": "01012100", "cfopCode": "5102", "taxSituation": "000", "quantity": "1", "unitPrice": "1.00"}),
        json!({"ncmCode": "01012100", "cfopCode": "5102", "taxSituation": "000", "quantity": "1", "unitPrice": "1.00", "itemTotalCents": "x"}),
    ];
    for arg in item_cases {
        let args = [arg];
        let res = call::run(&Request {
            id: "nfeCheck.checkItem",
            args: &args,
            options: &options,
        });
        assert!(matches!(res, Err(Failure::Request { .. })));
    }
}
