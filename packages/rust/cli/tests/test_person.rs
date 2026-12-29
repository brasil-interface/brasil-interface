//! The made-up person through the command line and `brasili mcp`. A seed that is not a whole number
//! from 1 to 2147483646 is refused by `testPerson.R1`. The shared spec cases already run through the
//! binary (`cli_smoke.rs`); these pin what a person and an MCP client read.

use std::error::Error;
use std::io::Write;
use std::process::{Command, Output, Stdio};

use serde_json::{Value, json};

type TestResult = Result<(), Box<dyn Error>>;

fn run(args: &[&str]) -> std::io::Result<Output> {
    Command::new(env!("CARGO_BIN_EXE_brasili"))
        .args(args)
        .output()
}

#[test]
fn the_person_of_a_seed_is_printed_as_json() -> TestResult {
    let output = run(&["test-person", "from-seed", "1"])?;
    assert_eq!(output.status.code(), Some(0));
    let person: Value = serde_json::from_slice(&output.stdout)?;
    assert_eq!(person["name"], "Fernanda Santos Vieira");
    assert_eq!(person["cpf"], "30328747262");
    Ok(())
}

#[test]
fn a_seed_that_is_not_a_whole_number_from_1_to_2147483646_is_refused() -> TestResult {
    for seed in ["0", "2147483647", "1.5", "x"] {
        let output = run(&["test-person", "from-seed", seed, "--json"])?;
        assert_eq!(output.status.code(), Some(1), "{seed}");
        let error: Value = serde_json::from_slice(&output.stdout)?;
        assert_eq!(error["error"]["kind"], "invalid_input", "{seed}");
        assert_eq!(error["error"]["rule"], "testPerson.R1", "{seed}");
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

#[test]
fn the_tool_gives_the_person_and_refuses_a_seed_that_is_no_whole_number() -> TestResult {
    let call = |seed: Value| json!({ "domain": "testPerson", "op": "fromSeed", "args": [seed] });
    let result = mcp_reply("convert", &call(json!(1)))?;
    assert_eq!(result.pointer("/isError"), Some(&json!(false)), "{result}");
    let person: Value = serde_json::from_str(text_of(&result)?)?;
    assert_eq!(person["name"], "Fernanda Santos Vieira");
    for seed in [json!(0), json!(1.5), json!("1")] {
        let result = mcp_reply("convert", &call(seed.clone()))?;
        assert_eq!(result.pointer("/isError"), Some(&json!(true)), "{seed}");
        let error: Value = serde_json::from_str(text_of(&result)?)?;
        assert_eq!(error["error"]["rule"], "testPerson.R1", "{seed}");
    }
    Ok(())
}
