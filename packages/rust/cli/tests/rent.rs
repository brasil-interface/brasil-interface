//! The rent through the command line and `brasili mcp`. The monthly changes are comma separated text,
//! or `""` for none, and the MCP tool takes a real list. A value that is not a list, an item that is not
//! text, or an amount that is not text is refused. The shared spec cases already run through the binary
//! (`cli_smoke.rs`); these pin what a person and an MCP client read.

use std::error::Error;
use std::io::Write;
use std::process::{Command, Output, Stdio};

use serde_json::{Value, json};

type TestResult = Result<(), Box<dyn Error>>;

/// Twelve monthly changes: 2500.00 becomes 2611.55 with the factor 1.04461836.
const RATES: [&str; 12] = [
    "0.52", "0.16", "1.31", "0.56", "0.43", "0.26", "0.24", "0.26", "-0.11", "0.48", "0.09", "0.18",
];

fn run(args: &[&str]) -> std::io::Result<Output> {
    Command::new(env!("CARGO_BIN_EXE_brasili"))
        .args(args)
        .output()
}

#[test]
fn the_rent_and_the_factor_are_printed_for_a_list_of_monthly_changes() -> TestResult {
    let rates = RATES.join(",");
    let output = run(&["rent", "adjust", "2500.00", &rates])?;
    assert_eq!(output.status.code(), Some(0));
    assert_eq!(
        String::from_utf8(output.stdout)?,
        "{\"amount\":\"2611.55\",\"factor\":\"1.04461836\"}\n"
    );
    Ok(())
}

#[test]
fn the_command_refuses_an_empty_list_a_bad_change_and_a_bad_amount() -> TestResult {
    let rates = RATES.join(",");
    let bad_change = rates.replacen("0.52", "x", 1);
    for (args, message) in [
        (
            vec!["rent", "adjust", "2500.00", ""],
            "rent.adjust: invalid_argument: monthlyRates must have 12 to 600 months\n",
        ),
        (
            vec!["rent", "adjust", "2500.00", &bad_change],
            "rent.adjust: invalid_argument: monthlyRates must be a list like 0.52\n",
        ),
        (
            vec!["rent", "adjust", "x", &rates],
            "rent.adjust: invalid_input: wrong length or characters\n",
        ),
    ] {
        let output = run(&args)?;
        assert_eq!(output.status.code(), Some(1), "{args:?}");
        assert_eq!(String::from_utf8(output.stderr)?, message, "{args:?}");
    }
    Ok(())
}

/// The result of one `tools/call` to `brasili mcp`.
fn mcp_reply(name: &str, arguments: &Value) -> Result<Value, Box<dyn Error>> {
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
    replies
        .into_iter()
        .find(|reply| reply["id"] == 2)
        .and_then(|reply| reply.get("result").cloned())
        .ok_or_else(|| "no reply to tools/call".into())
}

/// The text of a tool result.
fn text_of(result: &Value) -> Result<&str, Box<dyn Error>> {
    let text = result.pointer("/content/0/text").and_then(Value::as_str);
    Ok(text.ok_or("text")?)
}

/// The arguments of one `rent.adjust` call through the tool.
fn adjust(amount: &Value, rates: &Value) -> Value {
    json!({ "domain": "rent", "op": "adjust", "args": [amount, rates] })
}

#[test]
fn the_tool_takes_a_list_of_monthly_changes() -> TestResult {
    let result = mcp_reply("convert", &adjust(&json!("2500.00"), &json!(RATES)))?;
    assert_eq!(result.pointer("/isError"), Some(&json!(false)), "{result}");
    let text: Value = serde_json::from_str(text_of(&result)?)?;
    assert_eq!(text, json!({ "amount": "2611.55", "factor": "1.04461836" }));
    Ok(())
}

#[test]
fn the_tool_refuses_a_value_that_is_not_a_list_or_has_an_item_that_is_not_text() -> TestResult {
    for rates in [json!("0.52"), json!(["0.52", 5]), json!(["0.52", null])] {
        let result = mcp_reply("convert", &adjust(&json!("2500.00"), &rates))?;
        assert_eq!(result.pointer("/isError"), Some(&json!(true)), "{rates}");
        let error: Value = serde_json::from_str(text_of(&result)?)?;
        assert_eq!(error["error"]["kind"], "invalid_argument", "{rates}");
        assert_eq!(error["error"]["rule"], "rent.R2", "{rates}");
        assert_eq!(error["error"]["function"], "rent.adjust", "{rates}");
    }
    Ok(())
}

#[test]
fn the_tool_refuses_an_amount_that_is_not_text() -> TestResult {
    let result = mcp_reply("convert", &adjust(&json!(2500), &json!(RATES)))?;
    assert_eq!(result.pointer("/isError"), Some(&json!(true)), "{result}");
    Ok(())
}

#[test]
fn the_tool_gives_the_rule_of_the_library_error() -> TestResult {
    let too_few = json!(["0.52"]);
    let cases = [
        (adjust(&json!("2500.00"), &too_few), "rent.R3"),
        (adjust(&json!("x"), &json!(RATES)), "rent.R1"),
        (adjust(&json!("1000000000000.00"), &json!(RATES)), "rent.R8"),
    ];
    for (arguments, rule) in cases {
        let result = mcp_reply("convert", &arguments)?;
        assert_eq!(
            result.pointer("/isError"),
            Some(&json!(true)),
            "{arguments}"
        );
        let error: Value = serde_json::from_str(text_of(&result)?)?;
        assert_eq!(error["error"]["rule"], rule, "{arguments}");
    }
    Ok(())
}
