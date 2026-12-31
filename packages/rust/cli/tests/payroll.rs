//! Payroll calculations through the CLI and `brasili mcp`.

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
fn cli_runs_all_payroll_commands() -> TestResult {
    let cases = [
        (
            "calculate-inss",
            json!({ "grossSalary": "3000.00", "month": "2026-06" }),
        ),
        (
            "calculate-irpf",
            json!({ "grossSalary": "6000.00", "month": "2026-06", "dependents": 1 }),
        ),
        (
            "calculate-fgts",
            json!({ "grossSalary": "3000.00", "category": "standard" }),
        ),
        (
            "calculate-salary",
            json!({ "grossSalary": "6000.00", "month": "2026-06", "dependents": 1 }),
        ),
    ];
    for (op, payload) in cases {
        let ok = run(&["payroll", op, &payload.to_string()])?;
        assert_eq!(ok.status.code(), Some(0), "{op}");
        for bad in ["not-json", "{}", "{\"unknown\":1}"] {
            let err = run(&["payroll", op, bad])?;
            assert_eq!(err.status.code(), Some(1), "{op} {bad}");
        }
    }
    for (op, bad) in [
        (
            "calculate-irpf",
            json!({ "grossSalary": "6000.00", "month": "2026-06", "inss": 1 }),
        ),
        (
            "calculate-irpf",
            json!({ "grossSalary": "6000.00", "month": "2026-06", "dependents": "bad" }),
        ),
        (
            "calculate-irpf",
            json!({ "grossSalary": "6000.00", "month": "2026-06", "dependents": 1.5 }),
        ),
        (
            "calculate-irpf",
            json!({ "grossSalary": "6000.00", "month": "2026-06", "alimony": 1 }),
        ),
        (
            "calculate-irpf",
            json!({ "grossSalary": "6000.00", "month": "2026-06", "otherDeductions": 1 }),
        ),
        (
            "calculate-fgts",
            json!({ "grossSalary": "3000.00", "category": 1 }),
        ),
        (
            "calculate-salary",
            json!({ "grossSalary": "6000.00", "month": "2026-06", "dependents": "bad" }),
        ),
        (
            "calculate-salary",
            json!({ "grossSalary": "6000.00", "month": "2026-06", "alimony": 1 }),
        ),
        (
            "calculate-salary",
            json!({ "grossSalary": "6000.00", "month": "2026-06", "otherDeductions": 1 }),
        ),
        (
            "calculate-salary",
            json!({ "grossSalary": "6000.00", "month": "2026-06", "fgtsCategory": 1 }),
        ),
    ] {
        let err = run(&["payroll", op, &bad.to_string()])?;
        assert_eq!(err.status.code(), Some(1), "{op} {bad}");
    }
    Ok(())
}

#[test]
fn mcp_build_handles_payroll_ops() -> TestResult {
    let ok = mcp_reply(
        "build",
        &json!({
            "domain": "payroll",
            "op": "calculateSalary",
            "args": [{ "grossSalary": "5000.00", "month": "2026-06" }]
        }),
    )?;
    assert_eq!(ok.pointer("/isError"), Some(&json!(false)), "{ok}");

    let bad = mcp_reply(
        "build",
        &json!({
            "domain": "payroll",
            "op": "calculateSalary",
            "args": ["not-an-object"]
        }),
    )?;
    assert_eq!(bad.pointer("/isError"), Some(&json!(true)), "{bad}");
    Ok(())
}
