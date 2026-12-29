//! `brasili scan`: the CPFs and CNPJs in files or in stdin, by the rules of documentScan. It prints
//! where each one is and its mask, never the number itself. Each line is searched on its own, so a
//! file has no size cap; what cannot be searched is reported and exits 2, so exit 0 always means that
//! every input was read to its end and nothing was found.

use crate::output;

use brasil_interface::document_scan;
use clap::{Arg, ArgAction, ArgMatches, Command};
use serde_json::json;
use std::fs::File;
use std::io::{self, BufRead, BufReader};
use std::process::ExitCode;

const FOUND: u8 = 1;
const USAGE: u8 = 2;
const STDIN: &str = "-";

/// The `scan` command: `scan [FILE]... [--mask]`.
#[must_use]
pub fn command() -> Command {
    Command::new("scan")
        .about(
            "Find the CPFs and CNPJs in files or stdin, by check digit, and print each one masked",
        )
        .after_help(
            "Exits 0 when nothing is found, 1 when something is, 2 when an input cannot be read. \
             A number written in another form is not found, so 0 does not prove a file is clean.",
        )
        .arg(
            Arg::new("file")
                .num_args(0..)
                .help("The files to read; none, or -, reads stdin"),
        )
        .arg(
            Arg::new("mask")
                .long("mask")
                .action(ArgAction::SetTrue)
                .conflicts_with("json")
                .help("Print the text of one input with each CPF and CNPJ masked, and exit 0"),
        )
}

/// Runs `scan`. An input that fails does not stop the others.
#[must_use]
pub fn run(matches: &ArgMatches, json: bool) -> ExitCode {
    let files: Vec<&str> = matches
        .get_many::<String>("file")
        .map_or_else(|| vec![STDIN], |files| files.map(String::as_str).collect());
    let mask = matches.get_flag("mask");
    if mask && files.len() > 1 {
        eprintln!("brasili: --mask takes one input");
        return ExitCode::from(USAGE);
    }
    let mut code = 0;
    for file in files {
        let result = if file == STDIN {
            let stdin = io::stdin();
            scan_reader(file, &mut stdin.lock(), mask, json)
        } else {
            File::open(file)
                .map_err(|error| error.to_string())
                .and_then(|opened| scan_reader(file, &mut BufReader::new(opened), mask, json))
        };
        match result {
            Ok(Outcome::Done(found)) => code = code.max(found),
            Ok(Outcome::Stopped(stopped)) => {
                // The reader went away: the scan did not end, and 0 would say nothing was found.
                return if mask { stopped } else { USAGE.into() };
            }
            Err(message) => {
                eprintln!("brasili: {}: {}", output::escape(file), message);
                code = USAGE;
            }
        }
    }
    ExitCode::from(code)
}

enum Outcome {
    Done(u8),
    Stopped(ExitCode),
}

fn scan_reader(
    file: &str,
    reader: &mut dyn BufRead,
    mask: bool,
    json: bool,
) -> Result<Outcome, String> {
    let mut raw = Vec::new();
    let mut line_no = 0usize;
    let mut found_any = false;
    loop {
        raw.clear();
        let read = reader
            .read_until(b'\n', &mut raw)
            .map_err(|error| error.to_string())?;
        if read == 0 {
            break;
        }
        line_no += 1;
        if (line_no == 1 && (raw.starts_with(&[0xFF, 0xFE]) || raw.starts_with(&[0xFE, 0xFF])))
            || raw.contains(&0)
        {
            return Err(
                "UTF-16/UTF-32 or binary text is not supported, convert it to UTF-8".to_owned(),
            );
        }
        let end = if raw.ends_with(b"\r\n") {
            raw.truncate(raw.len() - 2);
            "\r\n"
        } else if raw.ends_with(b"\n") {
            raw.pop();
            "\n"
        } else {
            ""
        };
        let over_cap = |_| format!("line {line_no} is over 1,000,000 characters");
        let out = if mask {
            let line = std::str::from_utf8(&raw).map_err(|_| "not UTF-8 text".to_owned())?;
            format!("{}{end}", document_scan::mask(line).map_err(over_cap)?)
        } else {
            let line = String::from_utf8_lossy(&raw);
            let mut found = String::new();
            for item in document_scan::find(&line).map_err(over_cap)? {
                found_any = true;
                let (column, kind) = (item.start + 1, item.r#type);
                let masked = document_scan::mask(&item.value).unwrap_or_default();
                let place = if json {
                    json!({ "file": file, "line": line_no, "column": column, "type": kind, "masked": masked })
                        .to_string()
                } else {
                    format!(
                        "{}:{line_no}:{column}: {kind} {masked}",
                        output::escape(file)
                    )
                };
                found.push_str(&place);
                found.push('\n');
            }
            found
        };
        if !out.is_empty()
            && let Some(stopped) = output::write(&out)
        {
            return Ok(Outcome::Stopped(stopped));
        }
    }
    Ok(Outcome::Done(if !mask && found_any { FOUND } else { 0 }))
}
