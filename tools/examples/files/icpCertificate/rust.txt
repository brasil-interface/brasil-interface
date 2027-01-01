use brasil_interface_crypto::{Options, Purpose, inspect};
use std::fs::read_to_string;

fn main() {
    let certificate = read_to_string("certificate.pem").expect("a certificate");
    let options = Options {
        intermediates_pem: vec![read_to_string("intermediate.pem").expect("its CA")],
        purpose: Some(Purpose::Signing),
        ..Default::default()
    };
    let info = inspect(&certificate, &options).expect("a certificate that can be read");
    println!("{} {} {}", info.kind, info.status, info.failure_reason.unwrap_or_default());
}
