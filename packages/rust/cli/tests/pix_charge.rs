//! Pix charges through the command line: the four functions, the JSON body of a charge, and the refusals
//! of the record and of the library. The shared spec cases already run through the binary
//! (`cli_smoke.rs`); these pin what a person reads.

use std::error::Error;
use std::process::{Command, Output};

use brasili::call::Request;
use brasili::generated;
use serde_json::{Map, Value, json};

type TestResult = Result<(), Box<dyn Error>>;

const TXID: &str = "fc9a4366ff3d4964b5dbc6c91a8722d3";
const IMMEDIATE: &str = r#"{"receiver":"cobranca@example.com","amount":"37"}"#;
const DUE: &str = r#"{"receiver":"cobranca@example.com","amount":"123.45","dueDate":"2020-12-31","payerTaxId":"11222333000181","payerName":"Empresa de Alimentos SA"}"#;
/// The optional fields of each record, which a person may leave out.
const IMMEDIATE_OPTIONAL: [&str; 4] = ["payerTaxId", "payerName", "expiration", "message"];
const DUE_OPTIONAL: [&str; 11] = [
    "validityDays",
    "fineType",
    "fineValue",
    "interestType",
    "interestValue",
    "rebateType",
    "rebateValue",
    "discountType",
    "discountValue",
    "discountDate",
    "message",
];
/// The fields of a due charge that have no default.
const DUE_REQUIRED: [&str; 5] = ["receiver", "amount", "dueDate", "payerTaxId", "payerName"];

fn run(args: &[&str]) -> std::io::Result<Output> {
    Command::new(env!("CARGO_BIN_EXE_brasili"))
        .args(args)
        .output()
}

/// Stdout of a call that must exit 0.
fn stdout_of(args: &[&str]) -> Result<String, Box<dyn Error>> {
    let output = run(args)?;
    assert_eq!(output.status.code(), Some(0), "{args:?}");
    Ok(String::from_utf8(output.stdout)?)
}

/// The error object that `--json` prints for a call that must fail with exit 1.
fn error_of(args: &[&str]) -> Result<Value, Box<dyn Error>> {
    let mut words = args.to_vec();
    words.push("--json");
    let output = run(&words)?;
    assert_eq!(output.status.code(), Some(1), "{words:?}");
    let value: Value = serde_json::from_slice(&output.stdout)?;
    Ok(value.get("error").cloned().unwrap_or_default())
}

/// `record` with the field `name` set to `value`, or removed when `value` is `None`.
fn with_field(record: &str, name: &str, value: Option<Value>) -> Result<String, Box<dyn Error>> {
    let mut fields: Map<String, Value> = serde_json::from_str(record)?;
    match value {
        Some(value) => fields.insert(name.to_owned(), value),
        None => fields.remove(name),
    };
    Ok(Value::from(fields).to_string())
}

#[test]
fn is_valid_txid_tells_a_txid_from_a_word() -> TestResult {
    assert_eq!(stdout_of(&["pix-charge", "is-valid-txid", TXID])?, "true\n");
    assert_eq!(
        stdout_of(&["pix-charge", "is-valid-txid", "com-hifen-no-txid"])?,
        "false\n"
    );
    Ok(())
}

#[test]
fn build_immediate_takes_the_fields_as_a_record() -> TestResult {
    assert_eq!(
        stdout_of(&["pix-charge", "build-immediate", IMMEDIATE])?,
        format!(
            "{}\n",
            r#"{"calendario":{"expiracao":86400},"valor":{"original":"37.00"},"chave":"cobranca@example.com"}"#
        )
    );
    Ok(())
}

#[test]
fn build_due_takes_the_fields_as_a_record() -> TestResult {
    let body = stdout_of(&["pix-charge", "build-due", DUE])?;
    assert_eq!(
        body,
        format!(
            "{}\n",
            r#"{"calendario":{"dataDeVencimento":"2020-12-31","validadeAposVencimento":30},"devedor":{"cnpj":"11222333000181","nome":"Empresa de Alimentos SA"},"valor":{"original":"123.45"},"chave":"cobranca@example.com"}"#
        )
    );
    Ok(())
}

#[test]
fn an_error_names_the_rule_of_the_first_wrong_field() -> TestResult {
    let wrong = with_field(IMMEDIATE, "amount", Some(json!("0.00")))?;
    let error = error_of(&["pix-charge", "build-immediate", &wrong])?;
    assert_eq!(error["kind"], "invalid_argument");
    assert_eq!(error["function"], "pixCharge.buildImmediate");
    assert_eq!(error["rule"], "pixCharge.R5");
    Ok(())
}

#[test]
fn build_refuses_each_missing_required_field() -> TestResult {
    for name in ["receiver", "amount"] {
        let rest = with_field(IMMEDIATE, name, None)?;
        let error = error_of(&["pix-charge", "build-immediate", &rest])?;
        assert_eq!(error["kind"], "invalid_argument", "{name}");
        assert_eq!(error["rule"], "pixCharge.R3", "{name}");
    }
    for name in DUE_REQUIRED {
        let rest = with_field(DUE, name, None)?;
        let error = error_of(&["pix-charge", "build-due", &rest])?;
        assert_eq!(error["kind"], "invalid_argument", "{name}");
        assert_eq!(error["rule"], "pixCharge.R3", "{name}");
    }
    Ok(())
}

#[test]
fn build_refuses_a_field_that_is_not_text() -> TestResult {
    let records = [
        ("build-immediate", IMMEDIATE, IMMEDIATE_OPTIONAL.as_slice()),
        ("build-due", DUE, DUE_OPTIONAL.as_slice()),
    ];
    for (op, record, optional) in records {
        for &name in optional {
            let wrong = with_field(record, name, Some(json!(1)))?;
            let error = error_of(&["pix-charge", op, &wrong])?;
            assert_eq!(error["kind"], "invalid_argument", "{op} {name}");
            assert_eq!(error["rule"], "pixCharge.R3", "{op} {name}");
        }
    }
    Ok(())
}

#[test]
fn build_refuses_an_unknown_field_and_a_value_that_is_no_record() -> TestResult {
    for (op, record) in [("build-immediate", IMMEDIATE), ("build-due", DUE)] {
        let extra = record.replacen('{', r#"{"other":"1","#, 1);
        let error = error_of(&["pix-charge", op, &extra])?;
        assert_eq!(error["rule"], "C-OPT-1", "{op}");
        let error = error_of(&["pix-charge", op, "[]"])?;
        assert_eq!(error["kind"], "invalid_argument", "{op}");
    }
    Ok(())
}

#[test]
fn a_function_the_domain_does_not_have_is_refused() {
    let args = Vec::<Value>::new();
    let options = Map::new();
    let refused = generated::call(&Request {
        id: "pixCharge.nope",
        args: &args,
        options: &options,
    });
    assert!(refused.is_err(), "{refused:?}");
}

#[test]
fn get_last_payment_date_counts_the_closed_days_and_the_holidays_of_a_state() -> TestResult {
    assert_eq!(
        stdout_of(&["pix-charge", "get-last-payment-date", "2020-12-25", "0", ""])?,
        "2020-12-28\n"
    );
    assert_eq!(
        stdout_of(&[
            "pix-charge",
            "get-last-payment-date",
            "2020-12-25",
            "0",
            "2020-12-28",
        ])?,
        "2020-12-29\n"
    );
    // 9 July is a holiday in São Paulo, so the due day moves to 10 July.
    assert_eq!(
        stdout_of(&[
            "pix-charge",
            "get-last-payment-date",
            "2026-07-09",
            "0",
            "",
            "--uf",
            "SP",
        ])?,
        "2026-07-10\n"
    );
    Ok(())
}

#[test]
fn get_last_payment_date_refuses_what_the_library_refuses() -> TestResult {
    let closed = error_of(&[
        "pix-charge",
        "get-last-payment-date",
        "2020-12-25",
        "0",
        "nope",
    ])?;
    assert_eq!(closed["kind"], "invalid_argument");
    assert_eq!(closed["rule"], "pixCharge.R17");
    let due = error_of(&["pix-charge", "get-last-payment-date", "2020-02-30", "0", ""])?;
    assert_eq!(due["kind"], "invalid_input");
    assert_eq!(due["rule"], "pixCharge.R18");
    let days = error_of(&[
        "pix-charge",
        "get-last-payment-date",
        "2020-12-25",
        "-1",
        "",
    ])?;
    assert_eq!(days["rule"], "pixCharge.R18");
    let late = error_of(&[
        "pix-charge",
        "get-last-payment-date",
        "2020-12-25",
        "1000000000000000",
        "",
    ])?;
    assert_eq!(late["kind"], "out_of_range");
    assert_eq!(late["rule"], "pixCharge.R19");
    Ok(())
}
