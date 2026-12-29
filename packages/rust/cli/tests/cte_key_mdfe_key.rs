//! The CT-e and MDF-e access keys through the command line, `brasili explain` and `brasili mcp`: the
//! check, a build from a record and its refusal, the steps of the check digit, and the tools. The
//! shared spec cases already run through the binary (`cli_smoke.rs`); these pin what a person and an
//! MCP client read.

use std::error::Error;
use std::io::Write;
use std::process::{Command, Output, Stdio};

use serde_json::{Value, json};

type TestResult = Result<(), Box<dyn Error>>;

const CTE_KEY: &str = "35260747300005000101570010000000011000000010";
const CTE_KEY_BAD_DIGIT: &str = "35260747300005000101570010000000011000000011";
const MDFE_KEY: &str = "35260747300005000101580010000000011000000014";
const CTE_FIELDS: &str = r#"{"uf":"35","yearMonth":"2026-07","issuer":"47300005000101","model":"57","series":"001","number":"000000001","emissionType":"1","numericCode":"00000001"}"#;
const MDFE_FIELDS: &str = r#"{"uf":"35","yearMonth":"2026-07","issuer":"47300005000101","series":"001","number":"000000001","emissionType":"1","numericCode":"00000001"}"#;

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

#[test]
fn is_valid_tells_a_key_from_one_with_a_wrong_digit() -> TestResult {
    assert_eq!(stdout_of(&["cte-key", "is-valid", CTE_KEY])?, "true\n");
    assert_eq!(
        stdout_of(&["cte-key", "is-valid", CTE_KEY_BAD_DIGIT])?,
        "false\n"
    );
    Ok(())
}

#[test]
fn build_takes_the_fields_as_a_record() -> TestResult {
    assert_eq!(
        stdout_of(&["cte-key", "build", CTE_FIELDS])?,
        format!("{CTE_KEY}\n")
    );
    Ok(())
}

#[test]
fn build_names_the_rule_of_the_first_wrong_field() -> TestResult {
    let wrong = CTE_FIELDS.replace(r#""emissionType":"1""#, r#""emissionType":"2""#);
    let error = error_of(&["cte-key", "build", &wrong])?;
    assert_eq!(error["kind"], "invalid_argument");
    assert_eq!(error["rule"], "cteKey.R16");
    Ok(())
}

#[test]
fn build_refuses_each_missing_field() -> TestResult {
    for (domain, fields) in [("cte-key", CTE_FIELDS), ("mdfe-key", MDFE_FIELDS)] {
        let fields: serde_json::Map<String, Value> = serde_json::from_str(fields)?;
        for name in fields.keys() {
            let mut rest = fields.clone();
            rest.remove(name);
            let error = error_of(&[domain, "build", &Value::from(rest).to_string()])?;
            assert_eq!(error["kind"], "invalid_argument", "{domain} {name}");
            let rule = if domain == "cte-key" {
                "cteKey.R11"
            } else {
                "mdfeKey.R11"
            };
            assert_eq!(error["rule"], rule, "{domain} {name}");
        }
    }
    Ok(())
}

#[test]
fn build_refuses_an_unknown_field_and_a_value_that_is_no_record() -> TestResult {
    for (domain, fields) in [("cte-key", CTE_FIELDS), ("mdfe-key", MDFE_FIELDS)] {
        let extra = fields.replacen('{', r#"{"other":"1","#, 1);
        for bad in [extra.as_str(), "[]"] {
            let error = error_of(&[domain, "build", bad])?;
            assert_eq!(error["kind"], "invalid_argument", "{domain} {bad}");
        }
    }
    Ok(())
}

#[test]
fn explain_steps_through_the_check_digit() -> TestResult {
    let report: Value =
        serde_json::from_str(&stdout_of(&["explain", "cte-key", CTE_KEY, "--json"])?)?;
    assert_eq!(report["returns"]["valid"], true);
    assert_eq!(
        report.pointer("/returns/checkDigits/0/rule"),
        Some(&json!("cteKey.R6"))
    );

    // A wrong digit exits 1, and the steps still say which digit is wrong.
    let output = run(&["explain", "cte-key", CTE_KEY_BAD_DIGIT, "--json"])?;
    assert_eq!(output.status.code(), Some(1));
    let report: Value = serde_json::from_slice(&output.stdout)?;
    assert_eq!(report["returns"]["valid"], false);
    assert_eq!(
        report.pointer("/returns/checkDigits/0/ok"),
        Some(&json!(false))
    );
    Ok(())
}

/// The text of the result of one `tools/call` to `brasili mcp`, parsed as JSON.
fn mcp_call(name: &str, arguments: &Value) -> Result<Value, Box<dyn Error>> {
    let messages = [
        json!({ "jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {
            "protocolVersion": "2025-06-18", "capabilities": {},
            "clientInfo": { "name": "test", "version": "0" } } }),
        json!({ "jsonrpc": "2.0", "method": "notifications/initialized" }),
        json!({ "jsonrpc": "2.0", "id": 2, "method": "tools/call",
            "params": { "name": name, "arguments": arguments } }),
    ];
    let mut child = Command::new(env!("CARGO_BIN_EXE_brasili"))
        .arg("mcp")
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()?;
    let mut stdin = child.stdin.take().ok_or("stdin")?;
    for message in messages {
        writeln!(stdin, "{message}")?;
    }
    drop(stdin);
    let output = child.wait_with_output()?;
    let replies: Vec<Value> = String::from_utf8(output.stdout)?
        .lines()
        .map(serde_json::from_str)
        .collect::<Result<_, _>>()?;
    let result = replies
        .iter()
        .find(|reply| reply["id"] == 2)
        .ok_or("no reply to tools/call")?;
    assert_eq!(
        result.pointer("/result/isError"),
        Some(&json!(false)),
        "{result}"
    );
    let text = result
        .pointer("/result/content/0/text")
        .and_then(Value::as_str)
        .ok_or("text")?;
    Ok(serde_json::from_str(text)?)
}

#[test]
fn the_tools_check_and_build_both_keys() -> TestResult {
    let cte = json!({ "domain": "cteKey", "op": "isValid", "args": [CTE_KEY] });
    assert_eq!(mcp_call("validate", &cte)?, json!(true));
    let bad = json!({ "domain": "cteKey", "op": "isValid", "args": [CTE_KEY_BAD_DIGIT] });
    assert_eq!(mcp_call("validate", &bad)?, json!(false));

    let fields: Value = serde_json::from_str(MDFE_FIELDS)?;
    let build = json!({ "domain": "mdfeKey", "op": "build", "args": [fields] });
    assert_eq!(mcp_call("build", &build)?, json!(MDFE_KEY));
    Ok(())
}
