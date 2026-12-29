//! `brasili scan`: the CPFs and CNPJs in files or in stdin, by the rules of documentScan. It prints
//! where each one is and its mask, never the number itself. Each line is searched on its own, so a
//! file has no size cap; what cannot be searched is reported and exits 2, so exit 0 always means that
//! every input was read to its end and nothing was found.

use crate::output;

use brasil_interface::document_scan;
use clap::{Arg, ArgAction, ArgMatches, Command};
use serde_json::json;
use std::fs;
use std::io::{self, Read};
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
        let result = read(file).and_then(|bytes| {
            if mask {
                masked(bytes).map(|text| (text, 0))
            } else {
                report(file, &bytes, json)
            }
        });
        match result {
            Ok((text, found)) => {
                if let Some(stopped) = output::write(&text) {
                    // The reader went away: the scan did not end, and 0 would say nothing was found.
                    return if mask { stopped } else { USAGE.into() };
                }
                code = code.max(found);
            }
            Err(message) => {
                eprintln!("brasili: {}: {}", output::escape(file), message);
                code = USAGE;
            }
        }
    }
    ExitCode::from(code)
}

fn read(file: &str) -> Result<Vec<u8>, String> {
    let mut bytes = Vec::new();
    if file == STDIN {
        io::stdin().lock().read_to_end(&mut bytes).map(|_| bytes)
    } else {
        fs::read(file)
    }
    .map_err(|error| error.to_string())
    .and_then(|bytes| {
        // In UTF-16 every digit has a zero byte next to it, so nothing would be found.
        if bytes.starts_with(&[0xFF, 0xFE]) || bytes.starts_with(&[0xFE, 0xFF]) {
            Err("UTF-16 text is not supported, convert it to UTF-8".to_owned())
        } else {
            Ok(bytes)
        }
    })
}

/// The text with each document masked. Bytes that are not UTF-8 are refused, since they could not
/// be written back as they were.
fn masked(bytes: Vec<u8>) -> Result<String, String> {
    let text = String::from_utf8(bytes).map_err(|_| "not UTF-8 text".to_owned())?;
    each_line(&text, document_scan::mask).map(|lines| lines.join("\n"))
}

/// One line per document, and the exit code. Bytes that are not UTF-8 are read as an unknown
/// character: the documents are ASCII, so the ones in a Latin-1 file are found too.
fn report(file: &str, bytes: &[u8], json: bool) -> Result<(String, u8), String> {
    let text = String::from_utf8_lossy(bytes);
    let mut out = String::new();
    for (i, found) in each_line(&text, document_scan::find)?.iter().enumerate() {
        for item in found {
            let (line, column, kind) = (i + 1, item.start + 1, item.r#type);
            // One document is far under the cap, so its mask cannot fail.
            let mask = document_scan::mask(&item.value).unwrap_or_default();
            let place = if json {
                json!({ "file": file, "line": line, "column": column, "type": kind, "masked": mask })
                    .to_string()
            } else {
                format!("{}:{line}:{column}: {kind} {mask}", output::escape(file))
            };
            out.push_str(&place);
            out.push('\n');
        }
    }
    let code = if out.is_empty() { 0 } else { FOUND };
    Ok((out, code))
}

fn each_line<T>(
    text: &str,
    search: impl Fn(&str) -> Result<T, brasil_interface::Error>,
) -> Result<Vec<T>, String> {
    text.split('\n')
        .enumerate()
        .map(|(i, line)| {
            search(line).map_err(|_| format!("line {} is over 1,000,000 characters", i + 1))
        })
        .collect()
}
