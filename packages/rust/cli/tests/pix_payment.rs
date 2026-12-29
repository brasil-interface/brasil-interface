//! Received Pix through the command line: the refund request, the readers of the notifications, and
//! the refusals of the record and of the library. The shared spec cases already run through the binary
//! (`cli_smoke.rs`); these pin what a person reads.

use std::error::Error;
use std::process::{Command, Output};

use brasili::call::Request;
use brasili::generated;
use serde_json::{Map, Value, json};

type TestResult = Result<(), Box<dyn Error>>;

const REFUND: &str = r#"{"amount":"7.89","nature":"RETIRADA","description":"Troco"}"#;
const PIX: &str = r#"{"pix":[{"endToEndId":"E1","valor":"1.00","horario":"h"}]}"#;
/// The optional fields of a refund, which a person may leave out.
const REFUND_OPTIONAL: [&str; 2] = ["nature", "description"];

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

/// Whether the generated command of `id` refuses these arguments, as the record or text it reads.
fn refuses(id: &str, args: &[Value]) -> bool {
    let options = Map::new();
    generated::call(&Request {
        id,
        args,
        options: &options,
    })
    .is_err()
}

#[test]
fn build_refund_takes_the_fields_as_a_record() -> TestResult {
    assert_eq!(
        stdout_of(&["pix-payment", "build-refund", REFUND])?,
        "{\"valor\":\"7.89\",\"natureza\":\"RETIRADA\",\"descricao\":\"Troco\"}\n"
    );
    Ok(())
}

#[test]
fn the_readers_print_their_lists() -> TestResult {
    assert_eq!(
        stdout_of(&["pix-payment", "get-payments", PIX])?,
        "[{\"amount\":\"1.00\",\"endToEndId\":\"E1\",\"message\":null,\"paidAt\":\"h\",\"receiver\":null,\"txid\":null}]\n"
    );
    assert_eq!(
        stdout_of(&["pix-payment", "get-refunds", r#"{"pix":[]}"#])?,
        "[]\n"
    );
    assert_eq!(
        stdout_of(&[
            "pix-payment",
            "get-charges",
            r#"{"cobs":[{"txid":"t","status":"ATIVA"}]}"#
        ])?,
        "[{\"amount\":null,\"pixCode\":null,\"status\":\"ATIVA\",\"txid\":\"t\",\"type\":\"immediate\"}]\n"
    );
    Ok(())
}

#[test]
fn a_refund_refuses_the_record_and_the_library_names_the_rule() -> TestResult {
    let unknown = with_field(REFUND, "other", Some(json!("1")))?;
    let error = error_of(&["pix-payment", "build-refund", &unknown])?;
    assert_eq!(error["kind"], "invalid_argument");
    assert_eq!(error["rule"], "C-OPT-1");
    let missing = with_field(REFUND, "amount", None)?;
    let error = error_of(&["pix-payment", "build-refund", &missing])?;
    assert_eq!(error["rule"], "pixPayment.R1");
    let wrong = with_field(REFUND, "amount", Some(json!("0.00")))?;
    let error = error_of(&["pix-payment", "build-refund", &wrong])?;
    assert_eq!(error["function"], "pixPayment.buildRefund");
    assert_eq!(error["rule"], "pixPayment.R2");
    Ok(())
}

#[test]
fn a_refund_field_that_is_not_text_is_refused() -> TestResult {
    for name in REFUND_OPTIONAL.into_iter().chain(["amount"]) {
        let wrong = with_field(REFUND, name, Some(json!(1)))?;
        let error = error_of(&["pix-payment", "build-refund", &wrong])?;
        assert_eq!(error["kind"], "invalid_argument", "{name}");
        assert_eq!(error["rule"], "pixPayment.R1", "{name}");
    }
    Ok(())
}

#[test]
fn a_reader_refuses_a_body_that_is_not_a_notification() -> TestResult {
    let error = error_of(&["pix-payment", "get-payments", "[]"])?;
    assert_eq!(error["kind"], "invalid_input");
    assert_eq!(error["rule"], "pixPayment.R5");
    let error = error_of(&["pix-payment", "get-refunds", "{}"])?;
    assert_eq!(error["rule"], "pixPayment.R7");
    let error = error_of(&["pix-payment", "get-charges", "{}"])?;
    assert_eq!(error["rule"], "pixPayment.R8");
    Ok(())
}

#[test]
fn the_generated_commands_refuse_an_argument_of_the_wrong_kind() {
    assert!(refuses("pixPayment.buildRefund", &[json!("text")]));
    assert!(refuses("pixPayment.getPayments", &[json!(1)]));
    assert!(refuses("pixPayment.getRefunds", &[json!(1)]));
    assert!(refuses("pixPayment.getCharges", &[json!(1)]));
}
