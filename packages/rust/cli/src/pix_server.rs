//! `brasili pix-server`: a simulator of the Pix API, for the tests of a program that calls it. It
//! runs on this computer only, keeps everything in memory, and has no bank, login or certificate
//! behind it. The request bodies are checked by the library's own builders, so it takes the bodies
//! that the library builds (DEC-416).

mod bank;
mod clock;
mod forms;
mod payments;
mod record;

use crate::{http, output};

use bank::Bank;
use clap::{Arg, ArgMatches, Command, value_parser};
use std::net::{Ipv4Addr, TcpListener, TcpStream};
use std::process::ExitCode;
use std::sync::{Mutex, PoisonError};

const FAILED: u8 = 1;

/// The `pix-server` command: `pix-server [--port PORT]`.
#[must_use]
pub fn command() -> Command {
    Command::new("pix-server")
        .about("Run a simulator of the Pix API on this computer, for tests: no bank and no money")
        .after_help(
            "It listens on 127.0.0.1 only and forgets everything when it stops. \
             POST /simulador/pagar/{txid} pays a charge. \
             POST /simulador/rec/{idRec}/aprovar and /rejeitar answer for the payer.",
        )
        .arg(
            Arg::new("port")
                .long("port")
                .default_value("8080")
                .value_parser(value_parser!(u16))
                .help("The port to listen on; 0 picks a free one"),
        )
}

/// Runs `pix-server` until the process stops. The address goes to stdout when it is ready.
#[must_use]
pub fn run(matches: &ArgMatches) -> ExitCode {
    let port = matches.get_one::<u16>("port").copied().unwrap_or_default();
    let bound = TcpListener::bind((Ipv4Addr::LOCALHOST, port))
        .and_then(|listener| listener.local_addr().map(|address| (listener, address)));
    match bound {
        Ok((listener, address)) => {
            eprintln!(
                "SIMULATOR of the Pix API, for tests: no bank and no money. Ctrl+C stops it."
            );
            output::line(&format!("http://{address}")).unwrap_or_else(|| {
                let bank = Mutex::new(Bank::default());
                http::serve(&listener, move |stream| attend(stream, &bank))
            })
        }
        Err(error) => {
            eprintln!("brasili: cannot listen on port {port}: {error}");
            ExitCode::from(FAILED)
        }
    }
}

/// One request, one answer, then the notices it causes.
fn attend(mut stream: TcpStream, bank: &Mutex<Bank>) {
    let Some(request) = http::read(&mut stream) else {
        http::answer(&mut stream, &record::unreadable());
        return http::drain(&mut stream);
    };
    let (answer, notices) = bank
        .lock()
        .unwrap_or_else(PoisonError::into_inner)
        .answer(&request);
    http::answer(&mut stream, &answer);
    drop(stream);
    for notice in &notices {
        let sent = http::notify(notice);
        eprintln!("notice to {}: {sent}", output::escape(&notice.url));
    }
}
