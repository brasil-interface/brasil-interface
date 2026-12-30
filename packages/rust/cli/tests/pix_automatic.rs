//! Pix Automatic through the command line: the recurrence id, the four builders and the two readers,
//! and the refusals of the record and of the library. The shared spec cases already run through the
//! binary (`cli_smoke.rs`); these pin what a person reads.

use std::error::Error;
use std::process::{Command, Output};

use brasili::call::Request;
use brasili::generated;
use serde_json::{Map, Value, json};

type TestResult = Result<(), Box<dyn Error>>;

const ID: &str = "RR1234567820240115abcdefghijk";
const RECURRENCE: &str = r#"{"contract":"63100862","payerTaxId":"12345678909","payerName":"Fulano de Tal","startDate":"2024-04-01","frequency":"MENSAL","retryPolicy":"NAO_PERMITE"}"#;
const CONFIRMATION: &str = r#"{"recurrenceId":"RR1234567820240115abcdefghijk","expiresAt":"2023-12-20T12:17:11.926Z","payerTaxId":"12345678909","ispb":"91193552","account":"550689","branch":"2569"}"#;
const CHARGE: &str = r#"{"recurrenceId":"RR1234567820240115abcdefghijk","amount":"106.07","dueDate":"2024-04-15","account":"012682","accountType":"CORRENTE"}"#;
/// The fields a recurrence needs, which a person must give.
const RECURRENCE_REQUIRED: [&str; 6] = [
    "contract",
    "payerTaxId",
    "payerName",
    "startDate",
    "frequency",
    "retryPolicy",
];

fn run(args: &[&str]) -> std::io::Result<Output> {
    Command::new(env!("CARGO_BIN_EXE_brasili"))
        .args(args)
        .output()
}

/// Stdout of a call that must exit 0.
fn stdout_of(args: &[&str]) -> Result<String, Box<dyn Error>> {
    let output = run(args)?;
    assert_eq!(output.status.code(), Some(0), "{args:?}");
    Ok(String::from_utf8(output.stdout)?)
}

/// The error object that `--json` prints for a call that must fail with exit 1.
fn error_of(args: &[&str]) -> Result<Value, Box<dyn Error>> {
    let mut words = args.to_vec();
    words.push("--json");
    let output = run(&words)?;
    assert_eq!(output.status.code(), Some(1), "{words:?}");
    let value: Value = serde_json::from_slice(&output.stdout)?;
    Ok(value.get("error").cloned().unwrap_or_default())
}

/// `record` with the field `name` set to `value`, or removed when `value` is `None`.
fn with_field(record: &str, name: &str, value: Option<Value>) -> Result<String, Box<dyn Error>> {
    let mut fields: Map<String, Value> = serde_json::from_str(record)?;
    match value {
        Some(value) => fields.insert(name.to_owned(), value),
        None => fields.remove(name),
    };
    Ok(Value::from(fields).to_string())
}

/// Whether the generated command of `id` refuses these arguments, as the record or text it reads.
fn refuses(id: &str, args: &[Value]) -> bool {
    let options = Map::new();
    generated::call(&Request {
        id,
        args,
        options: &options,
    })
    .is_err()
}

#[test]
fn the_id_is_checked_and_its_parts_are_read() -> TestResult {
    assert_eq!(
        stdout_of(&["pix-automatic", "is-valid-recurrence-id", ID])?,
        "true\n"
    );
    assert_eq!(
        stdout_of(&["pix-automatic", "is-valid-recurrence-id", "nope"])?,
        "false\n"
    );
    assert_eq!(
        stdout_of(&["pix-automatic", "get-recurrence-info", ID])?,
        "{\"allowsRetry\":true,\"createdOn\":\"2024-01-15\",\"ispb\":\"12345678\"}\n"
    );
    let error = error_of(&["pix-automatic", "get-recurrence-info", "nope"])?;
    assert_eq!(error["kind"], "invalid_input");
    assert_eq!(error["rule"], "pixAutomatic.R1");
    Ok(())
}

#[test]
fn the_builders_take_their_fields_as_a_record() -> TestResult {
    assert_eq!(
        stdout_of(&["pix-automatic", "build-recurrence", RECURRENCE])?,
        "{\"vinculo\":{\"contrato\":\"63100862\",\"devedor\":{\"cpf\":\"12345678909\",\"nome\":\"Fulano de Tal\"}},\"calendario\":{\"dataInicial\":\"2024-04-01\",\"periodicidade\":\"MENSAL\"},\"politicaRetentativa\":\"NAO_PERMITE\"}\n"
    );
    assert_eq!(
        stdout_of(&["pix-automatic", "build-confirmation", CONFIRMATION])?,
        "{\"idRec\":\"RR1234567820240115abcdefghijk\",\"calendario\":{\"dataExpiracaoSolicitacao\":\"2023-12-20T12:17:11.926Z\"},\"destinatario\":{\"agencia\":\"2569\",\"conta\":\"550689\",\"cpf\":\"12345678909\",\"ispbParticipante\":\"91193552\"}}\n"
    );
    assert_eq!(
        stdout_of(&["pix-automatic", "build-charge", CHARGE])?,
        "{\"idRec\":\"RR1234567820240115abcdefghijk\",\"calendario\":{\"dataDeVencimento\":\"2024-04-15\"},\"valor\":{\"original\":\"106.07\"},\"ajusteDiaUtil\":true,\"recebedor\":{\"conta\":\"012682\",\"tipoConta\":\"CORRENTE\"}}\n"
    );
    Ok(())
}

#[test]
fn a_builder_refuses_a_missing_or_wrong_field_and_names_its_rule() -> TestResult {
    for name in RECURRENCE_REQUIRED {
        let rest = with_field(RECURRENCE, name, None)?;
        let error = error_of(&["pix-automatic", "build-recurrence", &rest])?;
        assert_eq!(error["kind"], "invalid_argument", "{name}");
        assert_eq!(error["rule"], "pixAutomatic.R3", "{name}");
    }
    let wrong = with_field(CHARGE, "accountType", Some(json!("X")))?;
    let error = error_of(&["pix-automatic", "build-charge", &wrong])?;
    assert_eq!(error["function"], "pixAutomatic.buildCharge");
    assert_eq!(error["rule"], "pixAutomatic.R12");
    for (op, record) in [
        ("build-recurrence", RECURRENCE),
        ("build-confirmation", CONFIRMATION),
        ("build-charge", CHARGE),
    ] {
        let extra = with_field(record, "other", Some(json!("1")))?;
        let error = error_of(&["pix-automatic", op, &extra])?;
        assert_eq!(error["rule"], "C-OPT-1", "{op}");
    }
    Ok(())
}

#[test]
fn a_builder_refuses_each_field_that_is_not_text() -> TestResult {
    let records = [
        (
            "build-recurrence",
            RECURRENCE,
            "contract payerTaxId payerName startDate frequency retryPolicy endDate description amount minimumAmount location txid",
        ),
        (
            "build-confirmation",
            CONFIRMATION,
            "recurrenceId expiresAt payerTaxId ispb account branch",
        ),
        (
            "build-charge",
            CHARGE,
            "recurrenceId amount dueDate account accountType branch adjustToBusinessDay message",
        ),
    ];
    for (op, record, names) in records {
        for name in names.split(' ') {
            let wrong = with_field(record, name, Some(json!(1)))?;
            let error = error_of(&["pix-automatic", op, &wrong])?;
            assert_eq!(error["rule"], "pixAutomatic.R3", "{op} {name}");
        }
    }
    Ok(())
}

#[test]
fn the_readers_print_their_lists_and_refuse_a_body_without_one() -> TestResult {
    let body = format!(
        r#"{{"recs":[{{"idRec":"{ID}","status":"REJEITADA","encerramento":{{"rejeicao":{{"codigo":"AP13","descricao":"No"}}}}}}]}}"#
    );
    assert_eq!(
        stdout_of(&["pix-automatic", "get-recurrences", &body])?,
        format!(
            "[{{\"reason\":\"No\",\"reasonCode\":\"AP13\",\"recurrenceId\":\"{ID}\",\"status\":\"REJEITADA\"}}]\n"
        )
    );
    let error = error_of(&["pix-automatic", "get-recurrences", "{}"])?;
    assert_eq!(error["rule"], "pixAutomatic.R15");
    let error = error_of(&["pix-automatic", "get-charges", "[]"])?;
    assert_eq!(error["kind"], "invalid_input");
    assert_eq!(error["rule"], "pixAutomatic.R14");
    Ok(())
}

#[test]
fn the_generated_commands_refuse_an_argument_of_the_wrong_kind() {
    assert!(refuses("pixAutomatic.isValidRecurrenceId", &[json!(1)]));
    assert!(refuses("pixAutomatic.getRecurrenceInfo", &[json!(1)]));
    assert!(refuses("pixAutomatic.buildRecurrence", &[json!("text")]));
    assert!(refuses("pixAutomatic.buildConfirmation", &[json!("text")]));
    assert!(refuses("pixAutomatic.buildCharge", &[json!("text")]));
    assert!(refuses("pixAutomatic.getRecurrences", &[json!(1)]));
    assert!(refuses("pixAutomatic.getCharges", &[json!(1)]));
}
