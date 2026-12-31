//! Termination pay calculation through the CLI and `brasili mcp`.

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

#[test]
fn cli_calculates_termination_pay_and_rejects_bad_records() -> TestResult {
    let payload = json!({
        "grossSalary": "3000.00",
        "admissionDate": "2024-01-15",
        "terminationDate": "2026-06-15",
        "terminationType": "dismissal_without_cause",
        "noticeMode": "indemnified",
        "fgtsBalance": "7200.00"
    })
    .to_string();
    let ok = run(&["termination", "calculate", &payload])?;
    assert_eq!(ok.status.code(), Some(0));
    let out: Value = serde_json::from_slice(&ok.stdout)?;
    assert_eq!(out["totalGross"], "8850.00");
    assert_eq!(out["fgtsFine"], "2880.00");

    for bad in [
        "not-json",
        "{}",
        "{\"grossSalary\":\"3000.00\",\"unknown\":1}",
        "{\"grossSalary\":\"3000.00\",\"admissionDate\":\"2024-01-15\",\"terminationDate\":\"2026-06-15\",\"terminationType\":\"dismissal_without_cause\",\"noticeMode\":\"indemnified\",\"expiredVacationPeriods\":-1}",
        "{\"grossSalary\":\"3000.00\",\"admissionDate\":\"2024-01-15\",\"terminationDate\":\"2026-06-15\",\"terminationType\":\"dismissal_without_cause\",\"noticeMode\":\"indemnified\",\"fgtsBalance\":123}",
    ] {
        let err = run(&["termination", "calculate", bad])?;
        assert_eq!(err.status.code(), Some(1), "{bad}");
    }
    Ok(())
}

#[test]
fn mcp_build_handles_termination_calculate() -> TestResult {
    let ok = mcp_reply(
        "build",
        &json!({
            "domain": "termination",
            "op": "calculate",
            "args": [{
                "grossSalary": "3000.00",
                "admissionDate": "2024-01-15",
                "terminationDate": "2026-06-15",
                "terminationType": "dismissal_without_cause",
                "noticeMode": "indemnified",
                "fgtsBalance": "7200.00"
            }]
        }),
    )?;
    assert_eq!(ok.pointer("/isError"), Some(&json!(false)), "{ok}");

    let bad = mcp_reply(
        "build",
        &json!({
            "domain": "termination",
            "op": "calculate",
            "args": ["not-an-object"]
        }),
    )?;
    assert_eq!(bad.pointer("/isError"), Some(&json!(true)), "{bad}");
    Ok(())
}
