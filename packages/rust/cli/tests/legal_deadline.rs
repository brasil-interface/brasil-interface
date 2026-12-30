//! The legal deadline through the command line, `brasili` batch and `brasili mcp`: a list of closed
//! days as comma separated text or `""`, the help of a function with a list, and a value that is not
//! a list or has an item that is not text. The shared spec cases already run through the binary
//! (`cli_smoke.rs`); these pin what a person and an MCP client read.

use std::error::Error;
use std::io::Write;
use std::process::{Command, Output, Stdio};

use serde_json::{Value, json};

type TestResult = Result<(), Box<dyn Error>>;

/// Monday 2 March 2026 is the start of each deadline below: 15 business days, with no closed days,
/// fall due on 23 March. With 19 March closed, on 24 March. With 19 and 20 March closed, on 25 March.
const START: &str = "2026-03-02";

fn run(args: &[&str]) -> std::io::Result<Output> {
    Command::new(env!("CARGO_BIN_EXE_brasili"))
        .args(args)
        .output()
}

/// Runs the binary with `input` on stdin.
fn run_with_input(args: &[&str], input: &str) -> Result<Output, Box<dyn Error>> {
    let mut child = Command::new(env!("CARGO_BIN_EXE_brasili"))
        .args(args)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()?;
    child
        .stdin
        .take()
        .ok_or("stdin")?
        .write_all(input.as_bytes())?;
    Ok(child.wait_with_output()?)
}

/// Stdout of a call that must exit 0.
fn stdout_of(args: &[&str]) -> Result<String, Box<dyn Error>> {
    let output = run(args)?;
    assert_eq!(output.status.code(), Some(0), "{args:?}");
    Ok(String::from_utf8(output.stdout)?)
}

#[test]
fn a_list_of_closed_days_is_comma_separated_text() -> TestResult {
    let two = stdout_of(&[
        "legal-deadline",
        "get-civil-due-date",
        START,
        "15",
        "2026-03-19,2026-03-20",
    ])?;
    assert_eq!(two, "2026-03-25\n");
    let one = stdout_of(&[
        "legal-deadline",
        "get-civil-due-date",
        START,
        "15",
        "2026-03-19",
    ])?;
    assert_eq!(one, "2026-03-24\n");
    Ok(())
}

#[test]
fn empty_text_is_the_empty_list() -> TestResult {
    let none = stdout_of(&["legal-deadline", "get-civil-due-date", START, "15", ""])?;
    assert_eq!(none, "2026-03-23\n");
    Ok(())
}

#[test]
fn the_help_of_a_function_with_a_list_says_how_to_give_it() -> TestResult {
    let help = stdout_of(&["legal-deadline", "get-civil-due-date", "--help"])?;
    assert!(
        help.contains("Values separated by commas, or \"\" for none"),
        "{help}"
    );
    Ok(())
}

#[test]
fn batch_takes_the_same_list_for_every_line() -> TestResult {
    let args = [
        "legal-deadline",
        "get-civil-due-date",
        "-",
        "15",
        "2026-03-19,2026-03-20",
    ];
    let output = run_with_input(&args, "2026-03-02\n2026-03-02\n")?;
    assert_eq!(output.status.code(), Some(0));
    assert_eq!(
        String::from_utf8(output.stdout)?,
        "2026-03-25\n2026-03-25\n"
    );

    let args = ["legal-deadline", "get-civil-due-date", "-", "15", ""];
    let output = run_with_input(&args, "2026-03-02\n")?;
    assert_eq!(output.status.code(), Some(0));
    assert_eq!(String::from_utf8(output.stdout)?, "2026-03-23\n");
    Ok(())
}

#[test]
fn batch_refuses_a_list_with_an_item_that_is_no_date() -> TestResult {
    // A trailing comma makes an empty item, which is no date and is not dropped.
    for list in ["2026-03-19,nope", "2026-03-19,"] {
        let args = ["legal-deadline", "get-civil-due-date", "-", "15", list];
        let output = run_with_input(&args, "2026-03-02\n")?;
        assert_eq!(output.status.code(), Some(1), "{list}");
        assert_eq!(
            String::from_utf8(output.stdout)?,
            "legalDeadline.getCivilDueDate: invalid_argument: closedDays must be a list of dates\n"
        );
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

/// The text of one `tools/call` that must succeed, parsed as JSON.
fn mcp_call(name: &str, arguments: &Value) -> Result<Value, Box<dyn Error>> {
    let result = mcp_reply(name, arguments)?;
    assert_eq!(result.pointer("/isError"), Some(&json!(false)), "{result}");
    Ok(serde_json::from_str(text_of(&result)?)?)
}

fn deadline(closed: &Value) -> Value {
    json!({
        "domain": "legalDeadline",
        "op": "getCivilDueDate",
        "args": [START, 15, closed],
    })
}

#[test]
fn the_tool_takes_a_list_of_closed_days_and_an_empty_one() -> TestResult {
    assert_eq!(
        mcp_call("lookup", &deadline(&json!(["2026-03-19"])))?,
        json!("2026-03-24")
    );
    assert_eq!(
        mcp_call("lookup", &deadline(&json!([])))?,
        json!("2026-03-23")
    );
    Ok(())
}

#[test]
fn the_tool_refuses_a_value_that_is_not_a_list_or_has_an_item_that_is_not_text() -> TestResult {
    for closed in [
        json!("2026-03-19"),
        json!(["2026-03-19", 5]),
        json!(["2026-03-19", null]),
    ] {
        let result = mcp_reply("lookup", &deadline(&closed))?;
        assert_eq!(result.pointer("/isError"), Some(&json!(true)), "{closed}");
        let error: Value = serde_json::from_str(text_of(&result)?)?;
        assert_eq!(error["error"]["kind"], "invalid_argument", "{closed}");
        assert_eq!(error["error"]["rule"], "legalDeadline.R3", "{closed}");
        assert_eq!(
            error["error"]["function"], "legalDeadline.getCivilDueDate",
            "{closed}"
        );
    }
    Ok(())
}

#[test]
fn the_urgent_criminal_deadline_counts_through_the_year_end_recess() -> TestResult {
    let urgent = json!({
        "domain": "legalDeadline",
        "op": "getUrgentCriminalDueDate",
        "args": ["2025-12-17", 5, []],
    });
    assert_eq!(mcp_call("lookup", &urgent)?, json!("2025-12-22"));
    let criminal = json!({
        "domain": "legalDeadline",
        "op": "getCriminalDueDate",
        "args": ["2025-12-17", 5, []],
    });
    assert_eq!(mcp_call("lookup", &criminal)?, json!("2026-01-23"));
    Ok(())
}

#[test]
fn the_retired_year_end_recess_option_is_refused() -> TestResult {
    // The MCP option is unknown, so the call is refused by name (C-OPT-1).
    let call = json!({
        "domain": "legalDeadline",
        "op": "getCriminalDueDate",
        "args": ["2025-12-17", 5, []],
        "options": { "yearEndRecess": false },
    });
    let result = mcp_reply("lookup", &call)?;
    assert_eq!(result.pointer("/isError"), Some(&json!(true)), "{result}");
    let error: Value = serde_json::from_str(text_of(&result)?)?;
    assert_eq!(error["error"]["kind"], "invalid_argument");
    assert_eq!(error["error"]["rule"], "C-OPT-1");
    assert!(
        error["error"]["message"]
            .as_str()
            .is_some_and(|m| m.contains("yearEndRecess")),
        "{error}"
    );

    // The command line has no such flag, so clap refuses it with the usage exit code.
    let output = run(&[
        "legal-deadline",
        "get-criminal-due-date",
        "2025-12-17",
        "5",
        "",
        "--no-year-end-recess",
    ])?;
    assert_eq!(output.status.code(), Some(2));
    Ok(())
}
