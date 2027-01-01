//! The certificate, the key, and what is not shown or written (`receivedInvoice.R2`, `receivedInvoice.R10`).

use std::process::Command;
use std::time::{Duration, Instant};
use std::{env, fs};

use base64::Engine as _;
use base64::engine::general_purpose::STANDARD;
use serde_json::{Value, json};

use super::certificates::{COMPANY, INVENTED, Issued, Key, random};
use super::empty;
use super::server::{Fake, saying};
use super::support::{
    compared, gzipped, list_request, no_secret, options_for, options_of, ruled, run,
};
use crate::received_invoice::document::{NFE, document_of};
use crate::received_invoice::xml::parse;
use crate::received_invoice::{
    GetByKeyRequest, GetByNsuRequest, Query, get_by_key, get_by_nsu, list_since, prepare,
};
use crate::{ApiError, ApiErrorKind};

const RULE: &str = "receivedInvoice.R2";
const CHILD: &str = "INVENTED_CHILD";

/// The error of a request with a change, if any. Nothing is sent.
fn refused(change: &Value) -> Option<ApiError> {
    let request = list_request(change);
    let options = options_of(&serde_json::Map::new());
    prepare(Query::Since, &request.company, "0", options).err()
}

fn is_refused(change: &Value, field: &str) {
    let wanted = ruled("invalid_argument", RULE, Some(field));
    compared(&refused(change).unwrap(), &wanted).unwrap();
}

/// The functions with the default options would ask the real service, so the request is a bad one.
#[test]
fn the_plain_functions_check_the_request() {
    let good = list_request(&json!({})).company;
    let mut list = list_request(&json!({}));
    list.company.tax_id.clear();
    let nsu = GetByNsuRequest {
        company: good.clone(),
        nsu: String::new(),
    };
    let key = GetByKeyRequest {
        company: good,
        key: String::new(),
    };
    for (error, field) in [
        (list_since(&list).unwrap_err(), "taxId"),
        (get_by_nsu(&nsu).unwrap_err(), "nsu"),
        (get_by_key(&key).unwrap_err(), "key"),
    ] {
        assert_eq!(error.field, Some(field));
    }
}

#[test]
fn a_request_shows_nothing_secret() {
    let list = list_request(&json!({}));
    let company = list.company.clone();
    let nsu = GetByNsuRequest {
        company: company.clone(),
        nsu: "7".to_owned(),
    };
    let key = GetByKeyRequest {
        company: company.clone(),
        key: "8".to_owned(),
    };
    for shown in [
        format!("{company:?} {company:#?}"),
        format!("{list:?} {list:#?}"),
        format!("{nsu:?} {key:?}"),
    ] {
        no_secret(&shown).unwrap();
        assert!(!shown.contains(&company.tax_id), "{shown}");
        assert!(shown.contains("environment: Production"), "{shown}");
    }
}

/// The three formats of OpenSSL.
#[test]
fn a_key_has_one_of_three_formats() {
    let middle = INVENTED.middle.pem();
    let rsa = Issued::new(COMPANY, Key::rsa(), Some(&INVENTED.middle));
    for (certificate, key) in [
        (INVENTED.company.pem(), INVENTED.company.key.sec1_pem()),
        (rsa.pem(), rsa.key.pkcs1_pem()),
        (rsa.pem(), rsa.key.pem()),
    ] {
        let server = Fake::new(saying(empty()));
        let change = json!({"certificatePem": certificate + &middle, "privateKeyPem": key});
        run("listSince", &change, options_for(&server, &Value::Null)).unwrap();
        assert_eq!(server.seen().len(), 1);
    }
}

/// A block that the reader would skip is refused: the chain would go without it.
#[test]
fn a_marker_out_of_its_place_is_refused() {
    let [company, middle] = [INVENTED.company.pem(), INVENTED.middle.pem()];
    for text in [
        format!("{}{middle}", company.trim_end()),
        format!("{company}x{middle}"),
        format!("{company}-----BEGIN CERTIFICATE-----\n{middle}"),
        format!("{company}-----BEGIN X-----\n{middle}"),
        format!("{company}{}", middle.replace("-----END ", "-----END X")),
        format!("{company}{}", middle.replacen('\n', "\n*", 1)),
    ] {
        is_refused(&json!({ "certificatePem": text }), "certificatePem");
    }
    // Lines may end as on any platform.
    for end in ["\r\n", "\r"] {
        let text = (company.clone() + &middle).replace('\n', end);
        assert_eq!(refused(&json!({ "certificatePem": text })), None);
    }
}

/// A key with a password in the old format of OpenSSL, and one that is no key.
#[test]
fn a_key_that_cannot_be_read_is_refused() {
    let key = INVENTED.company.key.sec1_pem();
    let locked = key.replacen('\n', "\nProc-Type: 4,ENCRYPTED\n\n", 1);
    let noise = super::certificates::pem("PRIVATE KEY", &random::<64>());
    let other = super::certificates::pem("RSA PRIVATE KEY", &random::<64>());
    for text in [locked, noise, other] {
        // In its turn: before the tax id, and not with its certificate at the end (receivedInvoice.R3).
        is_refused(
            &json!({"privateKeyPem": text, "taxId": "bad"}),
            "privateKeyPem",
        );
    }
}

/// Whatever byte of a certificate is damaged, the error is the one of its field, and nothing panics.
#[test]
fn a_damaged_certificate_is_a_bad_argument() {
    let company = &INVENTED.company;
    let mut found = 0;
    for at in 0..company.der.len() {
        if let Some(error) = refused(&json!({ "certificatePem": company.damaged(at) })) {
            assert_eq!(error.kind, ApiErrorKind::InvalidArgument);
            // Another key in it does not match.
            assert!(matches!(
                error.field,
                Some("certificatePem" | "privateKeyPem")
            ));
            found += 1;
        }
    }
    assert!(found > 0);
}

/// The document of a `docZip` with these bytes: whether it has a text, and its type.
fn unzipped(bytes: &[u8]) -> (Option<usize>, String) {
    let text = format!("<docZip>{}</docZip>", STANDARD.encode(bytes));
    let document = document_of(parse(&text, 10).unwrap().root_element());
    let size = document.xml.map(|xml| xml.len());
    (size, format!("{:?}", document.r#type))
}

#[test]
fn an_empty_document_is_unreadable() {
    let unreadable = "Unreadable".to_owned();
    assert_eq!(unzipped(b""), (None, unreadable.clone()));
    assert_eq!(unzipped(&gzipped(b"")), (Some(0), unreadable));
}

/// The reader of XML would skip both (`receivedInvoice.R5`).
#[test]
fn one_byte_order_mark_is_skipped() {
    assert!(parse("\u{feff}<a/>", 1).is_some());
    assert!(parse("\u{feff}\u{feff}<a/>", 1).is_none());
}

/// A text of more than 256 characters is no number, whatever a trim would leave of it (C-NORM-8).
#[test]
fn a_long_value_is_refused() {
    let tax_id = |size| format!("{:<size$}", "12ABC34501DE35");
    assert_eq!(refused(&json!({ "taxId": tax_id(256) })), None);
    let error = refused(&json!({ "taxId": tax_id(257) })).unwrap();
    compared(
        &error,
        &ruled("invalid_input", "receivedInvoice.R3", Some("taxId")),
    )
    .unwrap();
}

#[test]
fn a_tax_id_has_letters_and_digits_only() {
    for digits in 0..100 {
        let change = json!({ "taxId": format!("12ABC3450@DE{digits:02}") });
        assert_eq!(refused(&change).unwrap().field, Some("taxId"));
    }
    // The spaces around it are those of C-NORM-2.
    assert_eq!(refused(&json!({ "taxId": "\t12ABC34501DE35\u{a0}" })), None);
}

/// Both formats of an RSA key that is too small. The TLS says why only to who asks for the same format.
#[test]
fn a_weak_key_is_an_error_of_the_certificate() {
    let certificate = &INVENTED.weak;
    for key in [certificate.key.pem(), certificate.key.pkcs1_pem()] {
        let change = json!({"certificatePem": certificate.pem(), "privateKeyPem": key});
        is_refused(&change, "certificatePem");
    }
}

/// A root of another namespace is another document (`receivedInvoice.R5`).
#[test]
fn a_document_is_of_the_namespace_of_the_invoices() {
    for name in ["nfeProc", "resNFe", "procEventoNFe", "resEvento"] {
        let kind = |text: String| unzipped(&gzipped(text.as_bytes())).1;
        assert_eq!(kind(format!("<{name} xmlns='x'/>")), "Other");
        assert_ne!(kind(format!("<{name} xmlns='{NFE}'/>")), "Other");
    }
}

/// Each limit alone, at its last good value and one more (`receivedInvoice.R5`).
#[test]
fn a_text_over_a_limit_is_not_read() {
    let of = |inside: String| format!("<a>{inside}</a>");
    let check = |most: usize, text: &dyn Fn(usize) -> String| {
        assert!(parse(&text(most), 1500).is_some(), "{most}");
        assert!(parse(&text(most + 1), 1500).is_none(), "{most}");
    };
    check(1500, &|count| of("<b/>".repeat(count - 2)));
    check(1000, &|count| of("xmlns".repeat(count)));
    check(2000, &|count| of("'".to_owned() + &"\"".repeat(count - 1)));
    check(100, &|count| "<a>".repeat(count) + &"</a>".repeat(count));
}

/// The full 16 MiB of a reply takes the time to count in it, and the parser does not take the stack.
#[test]
fn a_hostile_text_is_quick() {
    let size = 1 << 24;
    let depth = 74_000;
    for text in [
        "<".repeat(size),
        "xmlns ".repeat(size / 6),
        "\"".repeat(size),
        "<a>".repeat(depth) + &"</a>".repeat(depth),
    ] {
        let began = Instant::now();
        assert!(parse(&text, 150_000).is_none());
        assert!(began.elapsed() < Duration::from_secs(5));
    }
}

/// Runs a test again on its own, in another process with this environment. True in that process.
fn is_child(name: &str, more: &[(&str, &str)]) -> bool {
    if env::var_os(CHILD).is_some() {
        return true;
    }
    let name = format!("received_invoice::tests::secret::{name}");
    let output = Command::new(env::current_exe().unwrap())
        .args([&name, "--exact", "--nocapture"])
        .env(CHILD, "1")
        .envs(more.iter().copied())
        .output()
        .unwrap();
    let [printed, errors] =
        [output.stdout, output.stderr].map(|text| String::from_utf8(text).unwrap());
    assert!(output.status.success(), "{printed} {errors}");
    assert_eq!(errors, "");
    let of_the_runner = |line: &str| {
        line.is_empty() || line.starts_with("running 1 test") || line.starts_with("test ")
    };
    assert!(printed.lines().all(of_the_runner), "{printed}");
    assert!(printed.contains("1 passed"), "{printed}");
    false
}

/// The library writes no file, prints nothing and uses no proxy, whatever the environment asks.
#[test]
fn the_environment_changes_nothing() {
    let folder = env::temp_dir().join(format!("invented-{:x?}", random::<8>()));
    let path = folder.to_str().unwrap();
    let keys = format!("{path}/keys");
    let proxy = "http://127.0.0.1:1";
    let more = [
        ("SSLKEYLOGFILE", keys.as_str()),
        ("TMPDIR", path),
        ("HOME", path),
        ("RUST_LOG", "trace"),
        ("ALL_PROXY", proxy),
        ("HTTPS_PROXY", proxy),
        ("https_proxy", proxy),
        ("HTTP_PROXY", proxy),
        ("NO_PROXY", ""),
    ];
    if env::var_os(CHILD).is_none() {
        fs::create_dir(&folder).unwrap();
    }
    if is_child("the_environment_changes_nothing", &more) {
        env::set_current_dir(env::temp_dir()).unwrap();
        let server = Fake::new(saying(empty()));
        run("listSince", &json!({}), options_for(&server, &Value::Null)).unwrap();
        return;
    }
    let files = fs::read_dir(&folder).unwrap().count();
    fs::remove_dir_all(&folder).unwrap();
    assert_eq!(files, 0);
}

/// A small gzip of 512 MiB is read up to 1 MiB (`receivedInvoice.R4`).
#[cfg(target_os = "linux")]
#[test]
fn a_gzip_bomb_stops_at_the_limit() {
    if !is_child("a_gzip_bomb_stops_at_the_limit", &[]) {
        return;
    }
    let bomb = gzipped(&vec![b' '; 1 << 20]).repeat(512);
    assert_eq!(unzipped(&bomb), (None, "Unreadable".to_owned()));
    let status = fs::read_to_string("/proc/self/status").unwrap();
    let most = status.lines().find_map(|line| line.strip_prefix("VmHWM:"));
    let most = most.unwrap().trim().trim_end_matches(" kB");
    assert!(most.parse::<u32>().unwrap() < 256 << 10, "{most} kB");
}
