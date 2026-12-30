//! `brasili pix-server`: a simulator of the Pix API, for the tests of a program that calls it. It
//! runs on this computer only, keeps everything in memory, and has no bank, login or certificate
//! behind it. The request bodies are checked by the library's own builders, so it takes the bodies
//! that the library builds (DEC-416).

mod bank;
mod clock;
mod forms;
mod http;
mod payments;
mod record;

use crate::output;

use bank::Bank;
use clap::{Arg, ArgMatches, Command, value_parser};
use std::net::{Ipv4Addr, TcpListener, TcpStream};
use std::process::ExitCode;
use std::sync::{Arc, Mutex, PoisonError};
use std::thread;
use std::time::Duration;

const FAILED: u8 = 1;
const PATIENCE: Duration = Duration::from_secs(10);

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
            output::line(&format!("http://{address}")).unwrap_or_else(|| serve(&listener))
        }
        Err(error) => {
            eprintln!("brasili: cannot listen on port {port}: {error}");
            ExitCode::from(FAILED)
        }
    }
}

/// Answers each connection on its own thread.
fn serve(listener: &TcpListener) -> ! {
    let bank = Arc::new(Mutex::new(Bank::default()));
    loop {
        // A connection that fails before it starts has no one to answer.
        listener.accept().into_iter().for_each(|(stream, _)| {
            let bank = Arc::clone(&bank);
            thread::spawn(move || attend(stream, &bank));
        });
    }
}

/// One request, one answer, then the notices it causes.
fn attend(mut stream: TcpStream, bank: &Mutex<Bank>) {
    // A client that stops in the middle frees its thread.
    _ = stream.set_read_timeout(Some(PATIENCE));
    let Some(request) = http::read(&mut stream) else {
        return http::refuse(&mut stream, &record::unreadable());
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
