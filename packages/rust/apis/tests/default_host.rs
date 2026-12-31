//! The public host each function calls when it gets no options.

use std::error::Error;
use std::io::{BufRead, BufReader, Write};
use std::net::{SocketAddr, TcpListener};
use std::process::Command;
use std::sync::mpsc;
use std::thread;

use brasil_interface_apis::{
    ApiError, ApiErrorKind, bcb_focus, bcb_ptax, bcb_rates, bcb_sgs, brasil_api, cep, ibge,
    ipeadata, senado, siconfi, tce_sp, tcu,
};

type TestResult = Result<(), Box<dyn Error>>;

/// Answers every connection with `reply`, then closes it. The receiver gets each request line.
fn fake(
    reply: impl AsRef<[u8]> + Send + 'static,
) -> std::io::Result<(SocketAddr, mpsc::Receiver<String>)> {
    let listener = TcpListener::bind("127.0.0.1:0")?;
    let address = listener.local_addr()?;
    let (sender, lines) = mpsc::channel();
    thread::spawn(move || {
        for mut stream in listener.incoming().flatten() {
            let mut line = String::new();
            let mut reader = BufReader::new(&stream);
            let _ = reader.read_line(&mut line);
            // Read the headers too: closing with unread data resets the connection.
            let mut rest = String::new();
            while reader.read_line(&mut rest).is_ok_and(|n| n > 2) {
                rest.clear();
            }
            let _ = sender.send(line);
            let _ = stream.write_all(reply.as_ref());
        }
    });
    Ok((address, lines))
}

/// Each function that takes no options calls the public host. A child process runs them behind a
/// proxy that refuses to connect, and the proxy sees which host they asked for.
#[test]
fn the_default_host_is_the_public_one() -> TestResult {
    let (address, lines) = fake("HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\n\r\n")?;
    let status = Command::new(std::env::current_exe()?)
        .args(["--exact", "calls_without_options", "--ignored"])
        .env("ALL_PROXY", format!("http://{address}"))
        .env("NO_PROXY", "")
        .status()?;
    assert!(status.success());
    let mut hosts: Vec<String> = lines.try_iter().collect();
    hosts.sort();
    hosts.dedup();
    assert_eq!(
        hosts,
        [
            "CONNECT api.bcb.gov.br:443 HTTP/1.1\r\n",
            "CONNECT apidatalake.tesouro.gov.br:443 HTTP/1.1\r\n",
            "CONNECT brasilapi.com.br:443 HTTP/1.1\r\n",
            "CONNECT certidoes.apps.tcu.gov.br:443 HTTP/1.1\r\n",
            "CONNECT dados-abertos.apps.tcu.gov.br:443 HTTP/1.1\r\n",
            "CONNECT legis.senado.leg.br:443 HTTP/1.1\r\n",
            "CONNECT olinda.bcb.gov.br:443 HTTP/1.1\r\n",
            "CONNECT servicodados.ibge.gov.br:443 HTTP/1.1\r\n",
            "CONNECT transparencia.tce.sp.gov.br:443 HTTP/1.1\r\n",
            "CONNECT viacep.com.br:443 HTTP/1.1\r\n",
            "CONNECT www.ipeadata.gov.br:443 HTTP/1.1\r\n",
        ]
    );
    Ok(())
}

#[test]
#[ignore = "run by the_default_host_is_the_public_one, behind its proxy"]
fn calls_without_options() {
    // Without the proxy these would reach the live services.
    assert!(std::env::var_os("ALL_PROXY").is_some());
    let calls: [fn() -> Option<ApiError>; 35] = [
        || bcb_sgs::get_series(433, "2024-01-01", "2024-01-01").err(),
        || bcb_sgs::selic("2024-01-01", "2024-01-01").err(),
        || bcb_sgs::ipca("2024-01-01", "2024-01-01").err(),
        || bcb_sgs::cdi("2024-01-01", "2024-01-01").err(),
        || bcb_ptax::get_rate("USD", "2024-03-15").err(),
        || bcb_focus::get_expectations("IPCA").err(),
        || bcb_rates::list_daily_periods().err(),
        || ibge::list_regions().err(),
        || ibge::list_states().err(),
        || ibge::list_municipalities("SP").err(),
        || ibge::get_municipality("3550308").err(),
        || ibge::get_cnae("4929902").err(),
        || ipeadata::get_metadata("PRECOS12_IPCA12").err(),
        || ipeadata::get_values("PRECOS12_IPCA12").err(),
        || brasil_api::cnpj("00344163000191").err(),
        || brasil_api::banks().err(),
        || brasil_api::ddd("11").err(),
        || brasil_api::holidays(2026).err(),
        || brasil_api::fipe().err(),
        || brasil_api::isbn("9788535902778").err(),
        || brasil_api::ncm("84713012").err(),
        || brasil_api::pix_participants().err(),
        || brasil_api::registro_br_availability("exemplo.com.br").err(),
        || brasil_api::rates().err(),
        || brasil_api::cptec(244).err(),
        || cep::get_address_info("01001000").err(),
        || cep::get_info_by_address("SP", "São Paulo", "Paulista").err(),
        || siconfi::list_entities().err(),
        || senado::list_senators().err(),
        || senado::get_senator(1).err(),
        || senado::get_matter(1).err(),
        || tce_sp::list_municipalities().err(),
        || {
            tce_sp::list_revenues(&tce_sp::RevenueQuery {
                municipality: "alfa".to_owned(),
                year: 2024,
                month: 1,
            })
            .err()
        },
        || tcu::list_rulings(0, 1).err(),
        || tcu::list_debarred_companies().err(),
    ];
    let kinds: Vec<_> = calls
        .map(thread::spawn)
        .into_iter()
        .map(|call| call.join().ok().flatten().map(|error| error.kind))
        .collect();
    assert_eq!(kinds, [Some(ApiErrorKind::Network); 35]);
}
