//! `brasili scan`, run as the real binary: files, stdin, `--json`, `--mask`, the exit codes, and that
//! a number found is never printed.

use std::error::Error;
use std::io::Write;
use std::path::PathBuf;
use std::process::{Command, Output, Stdio};

type TestResult = Result<(), Box<dyn Error>>;

const CPF: &str = "172.868.097-25";
const CNPJ: &str = "12ABC34501DE35";

fn scan(args: &[&str], stdin: &[u8]) -> Result<Output, Box<dyn Error>> {
    let mut child = Command::new(env!("CARGO_BIN_EXE_brasili"))
        .arg("scan")
        .args(args)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()?;
    child.stdin.take().ok_or("no stdin")?.write_all(stdin)?;
    Ok(child.wait_with_output()?)
}

/// A file of this test run, with its path as text.
fn file(name: &str, bytes: &[u8]) -> Result<String, Box<dyn Error>> {
    let path = PathBuf::from(env!("CARGO_TARGET_TMPDIR")).join(name);
    std::fs::write(&path, bytes)?;
    Ok(path.to_str().ok_or("path is not UTF-8")?.to_owned())
}

#[test]
fn stdin_gives_the_place_and_the_mask_of_each_document() -> TestResult {
    let text = format!("ok\r\nação {CPF} e {CNPJ}\n\n{CNPJ}");
    for args in [&[][..], &["-"]] {
        let out = scan(args, text.as_bytes())?;
        assert_eq!(out.status.code(), Some(1));
        assert_eq!(
            String::from_utf8(out.stdout)?,
            "-:2:6: cpf ***.868.097-**\n-:2:23: cnpj **.***.***/****-**\n-:4:1: cnpj **.***.***/****-**\n"
        );
    }
    Ok(())
}

#[test]
fn files_are_searched_in_order_and_a_clean_one_prints_nothing() -> TestResult {
    let clean = file("scan-clean.txt", b"172.868.097-26")?;
    let latin1 = file("scan-latin1.txt", b"a\xE7\xE3o 17286809725")?;
    let out = scan(&[&clean], b"")?;
    assert_eq!((out.status.code(), out.stdout.len()), (Some(0), 0));
    let out = scan(&[&clean, &latin1, "--json"], b"")?;
    assert_eq!(out.status.code(), Some(1));
    let line: serde_json::Value = serde_json::from_slice(&out.stdout)?;
    assert_eq!(
        line,
        serde_json::json!({ "file": latin1, "line": 1, "column": 6, "type": "cpf", "masked": "***.868.097-**" })
    );
    Ok(())
}

#[test]
fn an_input_that_cannot_be_searched_exits_2_and_the_others_still_run() -> TestResult {
    let leak = file("scan-leak.txt", CPF.as_bytes())?;
    let utf16 = file("scan-utf16.txt", b"\xFF\xFE1\x007\x00")?;
    let long = file("scan-long.txt", &vec![b'x'; 1_000_001])?;
    let out = scan(&["no-such-file", &utf16, &long, &leak], b"")?;
    assert_eq!(out.status.code(), Some(2));
    assert_eq!(String::from_utf8(out.stdout)?.lines().count(), 1);
    let stderr = String::from_utf8(out.stderr)?;
    for part in ["no-such-file: ", "UTF-16", "line 1 is over 1,000,000"] {
        assert!(stderr.contains(part), "{stderr}");
    }
    Ok(())
}

#[test]
fn mask_prints_the_text_and_keeps_every_other_byte() -> TestResult {
    let text = format!("a {CPF}\r\n\r\n{CNPJ}\tç\n");
    let out = scan(&["--mask"], text.as_bytes())?;
    assert_eq!(out.status.code(), Some(0));
    assert_eq!(
        String::from_utf8(out.stdout)?,
        "a ***.868.097-**\r\n\r\n**.***.***/****-**\tç\n"
    );
    Ok(())
}

#[test]
fn mask_refuses_two_inputs_json_and_text_it_could_not_write_back() -> TestResult {
    let clean = file("scan-mask-two.txt", b"ok")?;
    for (args, stdin) in [
        (&["--mask", &clean, &clean][..], &b""[..]),
        (&["--mask", "--json"], b""),
        (&["--mask"], b"\xE7"),
    ] {
        let out = scan(args, stdin)?;
        assert_eq!(
            (out.status.code(), out.stdout.len()),
            (Some(2), 0),
            "{args:?}"
        );
    }
    Ok(())
}

/// `brasili scan ... | head` stops reading early, which must not look like a clean input.
#[test]
fn a_closed_output_never_exits_0_when_something_was_found() -> TestResult {
    let leak = file("scan-closed.txt", CPF.as_bytes())?;
    for (args, code) in [(&[&*leak][..], 2), (&["--mask", &leak], 0)] {
        let (reader, writer) = std::io::pipe()?;
        drop(reader);
        let status = Command::new(env!("CARGO_BIN_EXE_brasili"))
            .arg("scan")
            .args(args)
            .stdout(writer)
            .status()?;
        assert_eq!(status.code(), Some(code), "{args:?}");
    }
    Ok(())
}

/// `document-scan` takes one text of up to 1,000,000 characters, here a line of stdin.
#[test]
fn the_document_scan_commands_refuse_a_text_over_the_cap() -> TestResult {
    let long = "a".repeat(1_000_001);
    for op in ["find", "mask"] {
        let mut child = Command::new(env!("CARGO_BIN_EXE_brasili"))
            .args(["document-scan", op, "-"])
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()?;
        child
            .stdin
            .take()
            .ok_or("no stdin")?
            .write_all(long.as_bytes())?;
        let out = child.wait_with_output()?;
        assert_eq!(out.status.code(), Some(1), "{op}");
        let text = String::from_utf8(out.stdout)?;
        assert!(text.contains(": invalid_input: "), "{text}");
    }
    Ok(())
}

#[test]
fn scan_preserves_crlf_line_endings_when_masking() -> Result<(), Box<dyn Error>> {
    let mut child = Command::new(env!("CARGO_BIN_EXE_brasili"))
        .args(["scan", "--mask"])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()?;
    if let Some(mut stdin) = child.stdin.take() {
        stdin.write_all(b"cpf 172.868.097-25\r\n")?;
    }
    let out = child.wait_with_output()?;
    assert_eq!(out.status.code(), Some(0));
    assert_eq!(String::from_utf8(out.stdout)?, "cpf ***.868.097-**\r\n");
    Ok(())
}

#[test]
fn scan_refuses_nul_bytes_such_as_utf16_without_bom() -> Result<(), Box<dyn Error>> {
    let mut child = Command::new(env!("CARGO_BIN_EXE_brasili"))
        .args(["scan"])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()?;
    if let Some(mut stdin) = child.stdin.take() {
        stdin.write_all(b"a\0b\n")?;
    }
    let out = child.wait_with_output()?;
    assert_eq!(out.status.code(), Some(2));
    Ok(())
}

/// Text with no ASCII has no NUL byte in UTF-16, so only its byte order mark tells what it is.
#[test]
fn scan_refuses_utf16_text_known_by_its_byte_order_mark_alone() -> TestResult {
    for bytes in [b"\xFF\xFE\x2D\x4E\x87\x65", b"\xFE\xFF\x4E\x2D\x65\x87"] {
        let out = scan(&[], bytes)?;
        assert_eq!((out.status.code(), out.stdout.len()), (Some(2), 0));
    }
    Ok(())
}

#[test]
fn scan_mask_refuses_line_over_cap() -> Result<(), Box<dyn Error>> {
    let mut child = Command::new(env!("CARGO_BIN_EXE_brasili"))
        .args(["scan", "--mask"])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()?;
    if let Some(mut stdin) = child.stdin.take() {
        stdin.write_all(&vec![b'a'; 1_000_001])?;
    }
    let out = child.wait_with_output()?;
    assert_eq!(out.status.code(), Some(2));
    Ok(())
}

#[test]
fn scan_refuses_directory_read_error() -> Result<(), Box<dyn Error>> {
    let out = Command::new(env!("CARGO_BIN_EXE_brasili"))
        .args(["scan", "."])
        .output()?;
    assert_eq!(out.status.code(), Some(2));
    Ok(())
}
