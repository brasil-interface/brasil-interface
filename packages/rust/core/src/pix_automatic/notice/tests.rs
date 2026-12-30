use super::*;

const ID: &str = "RR1234567820240115abcdefghijk";

#[test]
fn a_rejection_gives_its_reason_and_a_cancellation_is_the_second_choice() {
    let body = r#"{"recs":[{"idRec":"RECID","status":"REJEITADA","encerramento":{"rejeicao":{"codigo":"AP13","descricao":"Rejeitada"},"cancelamento":{"codigo":"X","descricao":"Y"}}},{"idRec":"RECID","status":"CANCELADA","encerramento":{"rejeicao":{},"cancelamento":{"codigo":"AP00","descricao":"Cancelada"}}},{"idRec":"RECID","status":"APROVADA"}]}"#;
    let notices = get_recurrences(&body.replace("RECID", ID)).unwrap();
    assert_eq!(notices[0].reason_code.as_deref(), Some("AP13"));
    assert_eq!(notices[0].reason.as_deref(), Some("Rejeitada"));
    assert_eq!(notices[1].reason_code.as_deref(), Some("AP00"));
    assert_eq!(notices[1].reason.as_deref(), Some("Cancelada"));
    assert_eq!(notices[2].reason_code, None);
    assert_eq!(notices[2].reason, None);
}

#[test]
fn a_recurrence_notification_without_its_list_is_refused() {
    for body in [r"{}", r#"{"recs":{}}"#] {
        assert_eq!(
            get_recurrences(body).unwrap_err().rule,
            "pixAutomatic.R15",
            "{body}"
        );
    }
    for body in [
        "[]",
        r#"{"recs":[1]}"#,
        r#"{"recs":[{"status":"x"}]}"#,
        r#"{"recs":[{"idRec":"a","status":"s","encerramento":1}]}"#,
        r#"{"recs":[{"idRec":"a","status":"s","encerramento":{"rejeicao":{"codigo":""}}}]}"#,
    ] {
        assert_eq!(
            get_recurrences(body).unwrap_err().rule,
            "pixAutomatic.R14",
            "{body}"
        );
    }
}

#[test]
fn a_charge_notification_keeps_its_amount_and_needs_its_list() {
    let body = r#"{"cobsr":[{"idRec":"RECID","txid":"t","status":"ATIVA","valor":{"original":"100.00"}},{"idRec":"RECID","txid":"u","status":"ATIVA"}]}"#;
    let charges = get_charges(&body.replace("RECID", ID)).unwrap();
    assert_eq!(charges[0].amount.as_deref(), Some("100.00"));
    assert_eq!(charges[1].amount, None);
    assert_eq!(get_charges("{}").unwrap_err().rule, "pixAutomatic.R16");
    for body in [
        r#"{"cobsr":[{"idRec":"a","status":"s"}]}"#,
        r#"{"cobsr":[{"idRec":"a","txid":"t","status":"s","valor":{"original":"1.5"}}]}"#,
    ] {
        assert_eq!(
            get_charges(body).unwrap_err().rule,
            "pixAutomatic.R14",
            "{body}"
        );
    }
}

#[test]
fn a_notice_names_each_field_it_reads() {
    let id = format!(r#""idRec":"{ID}""#);
    let bodies = [
        format!(r#"{{"recs":[{{{id},"encerramento":{{"rejeicao":1}}}}]}}"#),
        format!(r#"{{"recs":[{{{id},"encerramento":{{"cancelamento":1}}}}]}}"#),
        format!(
            r#"{{"recs":[{{{id},"status":"s","encerramento":{{"rejeicao":{{"descricao":1}}}}}}]}}"#
        ),
        format!(r#"{{"recs":[{{{id}}}]}}"#),
        r#"{"recs":[{"status":"s"}]}"#.to_owned(),
        r#"{"recs":[{"idRec":"a","status":"s","encerramento":1}]}"#.to_owned(),
    ];
    for body in bodies {
        assert_eq!(
            get_recurrences(&body).unwrap_err().rule,
            "pixAutomatic.R14",
            "{body}"
        );
    }
    let charges = [
        format!(r#"{{"cobsr":[{{{id},"txid":"t","status":"s","valor":1}}]}}"#),
        r#"{"cobsr":[{"status":"s","txid":"t"}]}"#.to_owned(),
    ];
    for body in charges {
        assert_eq!(
            get_charges(&body).unwrap_err().rule,
            "pixAutomatic.R14",
            "{body}"
        );
    }
    assert_eq!(get_recurrences("[]").unwrap_err().rule, "pixAutomatic.R14");
    assert_eq!(get_charges("[]").unwrap_err().rule, "pixAutomatic.R14");
}
