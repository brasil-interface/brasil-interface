use super::*;

const ID: &str = "RR1234567820240115abcdefghijk";
const TXID: &str = "33beb661beda44a8928fef47dbeb2dc5";

fn recurrence() -> RecurrenceInput {
    RecurrenceInput {
        contract: "63100862".to_owned(),
        payer_tax_id: "123.456.789-09".to_owned(),
        payer_name: "Fulano de Tal".to_owned(),
        start_date: "2024-04-01".to_owned(),
        frequency: "MENSAL".to_owned(),
        retry_policy: "NAO_PERMITE".to_owned(),
        ..Default::default()
    }
}

fn confirmation() -> ConfirmationInput {
    ConfirmationInput {
        recurrence_id: ID.to_owned(),
        expires_at: "2023-12-20T12:17:11.926Z".to_owned(),
        payer_tax_id: "12345678909".to_owned(),
        ispb: "91193552".to_owned(),
        account: "550689".to_owned(),
        branch: Some("2569".to_owned()),
    }
}

fn charge() -> RecurringChargeInput {
    RecurringChargeInput {
        recurrence_id: ID.to_owned(),
        amount: "106.07".to_owned(),
        due_date: "2024-04-15".to_owned(),
        account: "012682".to_owned(),
        account_type: "CORRENTE".to_owned(),
        ..Default::default()
    }
}

/// The field and the rule of the error of a call that must fail.
fn refused<T: std::fmt::Debug>(result: Result<T, Error>) -> (Option<&'static str>, &'static str) {
    let error = result.unwrap_err();
    assert_eq!(error.kind, crate::ErrorKind::InvalidArgument);
    (error.field, error.rule)
}

#[test]
fn an_id_has_its_shape_and_a_day_that_exists() {
    assert!(is_valid_recurrence_id(ID));
    assert!(is_valid_recurrence_id(&format!(" {ID} ")));
    assert!(is_valid_recurrence_id(&ID.replace("RR", "RN")));
    for bad in [
        "",
        "RR",
        "RR1234567820240115abcdefghij",
        "RR1234567820240115abcdefghijkx",
        "XR1234567820240115abcdefghijk",
        "RX1234567820240115abcdefghijk",
        "RRabcdefgh20240115abcdefghijk",
        "RR1234567820241315abcdefghijk",
        "RR1234567820240230abcdefghijk",
        "RR1234567820240a15abcdefghijk",
        "RR1234567820240115abcdefghij-",
        "RR1234567820240115abcdefghiéé",
        "RR12345678",
        "RR123456782024011",
    ] {
        assert!(!is_valid_recurrence_id(bad), "{bad}");
    }
}

#[test]
fn an_id_says_whether_it_allows_a_retry_and_when_it_was_made() {
    let info = get_recurrence_info(&format!(" {ID} ")).unwrap();
    assert_eq!(
        info,
        RecurrenceIdInfo {
            allows_retry: true,
            ispb: "12345678".to_owned(),
            created_on: "2024-01-15".to_owned(),
        }
    );
    assert!(
        !get_recurrence_info(&ID.replace("RR", "RN"))
            .unwrap()
            .allows_retry
    );
    assert_eq!(
        get_recurrence_info("nope").unwrap_err().rule,
        "pixAutomatic.R1"
    );
}

#[test]
fn a_recurrence_is_the_body_of_the_request() {
    let fixed = RecurrenceInput {
        minimum_amount: Some("50".to_owned()),
        ..recurrence()
    };
    assert_eq!(
        build_recurrence(&fixed).unwrap(),
        r#"{"vinculo":{"contrato":"63100862","devedor":{"cpf":"12345678909","nome":"Fulano de Tal"}},"calendario":{"dataInicial":"2024-04-01","periodicidade":"MENSAL"},"valor":{"valorMinimoRecebedor":"50.00"},"politicaRetentativa":"NAO_PERMITE"}"#
    );
    let full = RecurrenceInput {
        end_date: Some("2025-04-01".to_owned()),
        description: Some("Serviço".to_owned()),
        amount: Some("35".to_owned()),
        location: Some("0108".to_owned()),
        txid: Some(TXID.to_owned()),
        ..recurrence()
    };
    assert_eq!(
        build_recurrence(&full).unwrap(),
        r#"{"vinculo":{"contrato":"63100862","devedor":{"cpf":"12345678909","nome":"Fulano de Tal"},"objeto":"Serviço"},"calendario":{"dataInicial":"2024-04-01","dataFinal":"2025-04-01","periodicidade":"MENSAL"},"valor":{"valorRec":"35.00"},"politicaRetentativa":"NAO_PERMITE","loc":108,"ativacao":{"dadosJornada":{"txid":"33beb661beda44a8928fef47dbeb2dc5"}}}"#
    );
}

#[test]
fn a_recurrence_names_the_first_field_that_is_wrong() {
    let with = |change: fn(&mut RecurrenceInput)| {
        let mut fields = recurrence();
        change(&mut fields);
        fields
    };
    let cases: [(RecurrenceInput, &str, &str); 10] = [
        (
            with(|f| f.contract = "x".repeat(36)),
            "contract",
            "pixAutomatic.R4",
        ),
        (
            with(|f| f.payer_tax_id = "1".to_owned()),
            "payerTaxId",
            "pixAutomatic.R4",
        ),
        (
            with(|f| f.payer_name = String::new()),
            "payerName",
            "pixAutomatic.R4",
        ),
        (
            with(|f| f.payer_name = "a\u{1}".to_owned()),
            "payerName",
            "pixAutomatic.R4",
        ),
        (
            with(|f| f.start_date = "2024-02-30".to_owned()),
            "startDate",
            "pixAutomatic.R6",
        ),
        (
            with(|f| f.frequency = "DIARIO".to_owned()),
            "frequency",
            "pixAutomatic.R5",
        ),
        (
            with(|f| f.retry_policy = "X".to_owned()),
            "retryPolicy",
            "pixAutomatic.R5",
        ),
        (
            with(|f| f.end_date = Some("2024-03-01".to_owned())),
            "endDate",
            "pixAutomatic.R6",
        ),
        (
            with(|f| f.end_date = Some("2024-13-01".to_owned())),
            "endDate",
            "pixAutomatic.R6",
        ),
        (
            with(|f| f.description = Some("x".repeat(36))),
            "description",
            "pixAutomatic.R4",
        ),
    ];
    for (fields, field, rule) in cases {
        assert_eq!(refused(build_recurrence(&fields)), (Some(field), rule));
    }
}

#[test]
fn a_recurrence_names_the_money_and_location_fields_that_are_wrong() {
    let with = |change: fn(&mut RecurrenceInput)| {
        let mut fields = recurrence();
        change(&mut fields);
        fields
    };
    let cases: [(RecurrenceInput, &str, &str); 8] = [
        (
            with(|f| f.amount = Some("0".to_owned())),
            "amount",
            "pixAutomatic.R7",
        ),
        (
            with(|f| {
                f.amount = Some("1".to_owned());
                f.minimum_amount = Some("1".to_owned());
            }),
            "minimumAmount",
            "pixAutomatic.R7",
        ),
        (
            with(|f| f.minimum_amount = Some("abc".to_owned())),
            "minimumAmount",
            "pixAutomatic.R7",
        ),
        (
            with(|f| f.location = Some("9007199254740992".to_owned())),
            "location",
            "pixAutomatic.R8",
        ),
        (
            with(|f| f.location = Some("+1".to_owned())),
            "location",
            "pixAutomatic.R8",
        ),
        (
            with(|f| f.txid = Some(format!(" {TXID}"))),
            "txid",
            "pixAutomatic.R8",
        ),
        (
            with(|f| f.txid = Some(String::new())),
            "txid",
            "pixAutomatic.R8",
        ),
        (
            with(|f| f.description = Some(String::new())),
            "description",
            "pixAutomatic.R4",
        ),
    ];
    for (fields, field, rule) in cases {
        assert_eq!(refused(build_recurrence(&fields)), (Some(field), rule));
    }
}

#[test]
fn the_largest_location_is_the_largest_safe_integer() {
    let fields = RecurrenceInput {
        location: Some("9007199254740991".to_owned()),
        ..recurrence()
    };
    assert!(
        build_recurrence(&fields)
            .unwrap()
            .contains(r#""loc":9007199254740991"#)
    );
}

#[test]
fn a_confirmation_is_the_body_of_the_request() {
    assert_eq!(
        build_confirmation(&confirmation()).unwrap(),
        r#"{"idRec":"RR1234567820240115abcdefghijk","calendario":{"dataExpiracaoSolicitacao":"2023-12-20T12:17:11.926Z"},"destinatario":{"agencia":"2569","conta":"550689","cpf":"12345678909","ispbParticipante":"91193552"}}"#
    );
    let no_branch = ConfirmationInput {
        branch: None,
        ..confirmation()
    };
    assert!(
        build_confirmation(&no_branch)
            .unwrap()
            .contains(r#""destinatario":{"conta":"550689""#)
    );
}

#[test]
fn an_expiry_is_an_rfc_3339_time_on_a_day_that_exists() {
    for good in [
        "2023-12-20T12:17:11Z",
        "2023-12-20T23:59:59.1-03:00",
        "2023-12-20T00:00:00+14:00",
    ] {
        let fields = ConfirmationInput {
            expires_at: good.to_owned(),
            ..confirmation()
        };
        assert!(build_confirmation(&fields).is_ok(), "{good}");
    }
    for bad in [
        "2023-12-20 12:17:11Z",
        "2023-12-20T12:17Z",
        "2023-12-20T24:00:00Z",
        "2023-12-20T12:60:00Z",
        "2023-12-20T12:17:11z",
        "2023-12-20T12:17:11.Z",
        "2023-12-20T12:17:11+3:00",
        "2023-12-20T12:17:11+03:00x",
        "2023-12-20T12:17:11",
        "2023-12-20T12:17:11-03:0",
        "2023-12-20T12:17:11+24:00",
        "2023-02-30T12:00:00Z",
        "é023-12-20T12:17:11Z",
        "2023-12-2",
    ] {
        let fields = ConfirmationInput {
            expires_at: bad.to_owned(),
            ..confirmation()
        };
        assert_eq!(
            refused(build_confirmation(&fields)),
            (Some("expiresAt"), "pixAutomatic.R10"),
            "{bad}"
        );
    }
}

#[test]
fn a_confirmation_names_the_first_field_that_is_wrong() {
    let with = |change: fn(&mut ConfirmationInput)| {
        let mut fields = confirmation();
        change(&mut fields);
        fields
    };
    let cases: [(ConfirmationInput, &str, &str); 8] = [
        (
            with(|f| f.recurrence_id = "x".to_owned()),
            "recurrenceId",
            "pixAutomatic.R9",
        ),
        (
            with(|f| f.payer_tax_id = "1".to_owned()),
            "payerTaxId",
            "pixAutomatic.R11",
        ),
        (
            with(|f| f.ispb = "9119355".to_owned()),
            "ispb",
            "pixAutomatic.R11",
        ),
        (
            with(|f| f.ispb = "9119355a".to_owned()),
            "ispb",
            "pixAutomatic.R11",
        ),
        (
            with(|f| f.account = "5".repeat(21)),
            "account",
            "pixAutomatic.R11",
        ),
        (
            with(|f| f.account = "5\u{1}".to_owned()),
            "account",
            "pixAutomatic.R11",
        ),
        (
            with(|f| f.branch = Some(String::new())),
            "branch",
            "pixAutomatic.R11",
        ),
        (
            with(|f| f.branch = Some("12345".to_owned())),
            "branch",
            "pixAutomatic.R11",
        ),
    ];
    for (fields, field, rule) in cases {
        assert_eq!(refused(build_confirmation(&fields)), (Some(field), rule));
    }
}

#[test]
fn a_charge_is_the_body_of_the_request() {
    assert_eq!(
        build_charge(&charge()).unwrap(),
        r#"{"idRec":"RR1234567820240115abcdefghijk","calendario":{"dataDeVencimento":"2024-04-15"},"valor":{"original":"106.07"},"ajusteDiaUtil":true,"recebedor":{"conta":"012682","tipoConta":"CORRENTE"}}"#
    );
    let full = RecurringChargeInput {
        message: Some("Serviço".to_owned()),
        branch: Some("9708".to_owned()),
        adjust_to_business_day: Some("false".to_owned()),
        ..charge()
    };
    assert_eq!(
        build_charge(&full).unwrap(),
        r#"{"idRec":"RR1234567820240115abcdefghijk","infoAdicional":"Serviço","calendario":{"dataDeVencimento":"2024-04-15"},"valor":{"original":"106.07"},"ajusteDiaUtil":false,"recebedor":{"agencia":"9708","conta":"012682","tipoConta":"CORRENTE"}}"#
    );
}

#[test]
fn a_charge_names_the_first_field_that_is_wrong() {
    let with = |change: fn(&mut RecurringChargeInput)| {
        let mut fields = charge();
        change(&mut fields);
        fields
    };
    let cases: [(RecurringChargeInput, &str, &str); 9] = [
        (
            with(|f| f.recurrence_id = "1".to_owned()),
            "recurrenceId",
            "pixAutomatic.R9",
        ),
        (
            with(|f| f.amount = "0".to_owned()),
            "amount",
            "pixAutomatic.R7",
        ),
        (
            with(|f| f.due_date = "2024-02-30".to_owned()),
            "dueDate",
            "pixAutomatic.R6",
        ),
        (
            with(|f| f.account = String::new()),
            "account",
            "pixAutomatic.R11",
        ),
        (
            with(|f| f.account_type = "X".to_owned()),
            "accountType",
            "pixAutomatic.R12",
        ),
        (
            with(|f| f.branch = Some("12345".to_owned())),
            "branch",
            "pixAutomatic.R11",
        ),
        (
            with(|f| f.adjust_to_business_day = Some("yes".to_owned())),
            "adjustToBusinessDay",
            "pixAutomatic.R13",
        ),
        (
            with(|f| f.message = Some("a\u{1}".to_owned())),
            "message",
            "pixAutomatic.R4",
        ),
        (
            with(|f| f.message = Some("x".repeat(141))),
            "message",
            "pixAutomatic.R4",
        ),
    ];
    for (fields, field, rule) in cases {
        assert_eq!(refused(build_charge(&fields)), (Some(field), rule));
    }
}

#[test]
fn a_long_id_is_refused_before_it_is_read() {
    assert!(!is_valid_recurrence_id(&"R".repeat(300)));
}
