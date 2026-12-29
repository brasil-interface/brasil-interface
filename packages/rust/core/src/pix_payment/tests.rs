use super::*;
use crate::ErrorKind;

fn refund(amount: &str) -> RefundInput {
    RefundInput {
        amount: amount.to_owned(),
        ..Default::default()
    }
}

/// The rule and the field of the error of a refund.
fn refused(fields: &RefundInput) -> (Option<&'static str>, &'static str) {
    let error = build_refund(fields).unwrap_err();
    assert_eq!(error.kind, ErrorKind::InvalidArgument);
    (error.field, error.rule)
}

#[test]
fn a_refund_is_the_body_with_the_fields_given() {
    assert_eq!(
        build_refund(&refund("7.89")).unwrap(),
        r#"{"valor":"7.89"}"#
    );
    let full = RefundInput {
        nature: Some("RETIRADA".to_owned()),
        description: Some("Troco \"devolvido\" \\".to_owned()),
        ..refund("7.89")
    };
    assert_eq!(
        build_refund(&full).unwrap(),
        r#"{"valor":"7.89","natureza":"RETIRADA","descricao":"Troco \"devolvido\" \\"}"#
    );
}

#[test]
fn a_refund_names_the_first_field_that_is_wrong() {
    assert_eq!(refused(&refund("0.00")), (Some("amount"), "pixPayment.R2"));
    let nature = RefundInput {
        nature: Some("ORIGINAL ".to_owned()),
        ..refund("7.89")
    };
    assert_eq!(refused(&nature), (Some("nature"), "pixPayment.R3"));
    let empty = RefundInput {
        description: Some(String::new()),
        ..refund("7.89")
    };
    assert_eq!(refused(&empty), (Some("description"), "pixPayment.R4"));
    let long = RefundInput {
        description: Some("x".repeat(141)),
        ..refund("7.89")
    };
    assert_eq!(refused(&long), (Some("description"), "pixPayment.R4"));
    let control = RefundInput {
        description: Some("a\u{1}b".to_owned()),
        ..refund("7.89")
    };
    assert_eq!(refused(&control), (Some("description"), "pixPayment.R4"));
}

#[test]
fn a_payment_keeps_its_optional_fields() {
    let body = r#"{"pix":[{"endToEndId":"E1","valor":"1.00","horario":"h","txid":"t","chave":"cobranca@example.com","infoPagador":"m","ignored":{}}]}"#;
    let payment = &get_payments(body).unwrap()[0];
    assert_eq!(
        (
            payment.txid.as_deref(),
            payment.receiver.as_deref(),
            payment.message.as_deref()
        ),
        (Some("t"), Some("cobranca@example.com"), Some("m"))
    );
}

#[test]
fn a_notification_without_a_list_of_payments_is_refused() {
    for body in [r"{}", r#"{"pix":"x"}"#, r#"{"pix":null}"#] {
        assert_eq!(
            get_payments(body).unwrap_err().rule,
            "pixPayment.R6",
            "{body}"
        );
    }
    for body in [
        "[1]",
        r#"{"pix":[1]}"#,
        r#"{"pix":[{"endToEndId":""}]}"#,
        r#"{"pix":[{"endToEndId":"E","valor":"1","horario":"h"}]}"#,
        r#"{"pix":[{"endToEndId":"E","valor":"1.00","horario":"h","txid":1}]}"#,
    ] {
        assert_eq!(
            get_payments(body).unwrap_err().rule,
            "pixPayment.R5",
            "{body}"
        );
    }
}

#[test]
fn refunds_come_with_their_payment_and_the_default_nature() {
    let body = r#"{"pix":[{"endToEndId":"E1","devolucoes":[{"id":"1","rtrId":"D1","valor":"10.00","horario":{"solicitacao":"s","liquidacao":"l"},"status":"DEVOLVIDO","motivo":"m"},{"id":"2","rtrId":"D2","valor":"1.00","horario":{},"status":"NAO_REALIZADO","natureza":"RETIRADA"}]},{"endToEndId":"E2"}]}"#;
    let refunds = get_refunds(body).unwrap();
    assert_eq!(refunds.len(), 2);
    assert_eq!(refunds[0].nature, "ORIGINAL");
    assert_eq!(refunds[0].requested_at.as_deref(), Some("s"));
    assert_eq!(refunds[0].settled_at.as_deref(), Some("l"));
    assert_eq!(refunds[0].reason.as_deref(), Some("m"));
    assert_eq!(refunds[1].nature, "RETIRADA");
    assert_eq!(refunds[1].settled_at, None);
}

#[test]
fn a_refund_notification_without_a_list_of_payments_is_refused() {
    for body in [r"{}", r#"{"pix":{}}"#] {
        assert_eq!(
            get_refunds(body).unwrap_err().rule,
            "pixPayment.R7",
            "{body}"
        );
    }
    for body in [
        r#"{"pix":[{"endToEndId":"E","devolucoes":{}}]}"#,
        r#"{"pix":[{"endToEndId":"E","devolucoes":[1]}]}"#,
        r#"{"pix":[{"endToEndId":"E","devolucoes":[{"id":"1","rtrId":"D","valor":"1.00","status":"S"}]}]}"#,
        r#"{"pix":[{"endToEndId":"E","devolucoes":[{"id":"1","rtrId":"D","valor":"1.00","horario":1,"status":"S"}]}]}"#,
    ] {
        assert_eq!(
            get_refunds(body).unwrap_err().rule,
            "pixPayment.R5",
            "{body}"
        );
    }
}

#[test]
fn charges_list_the_immediate_ones_then_the_due_ones() {
    let body = r#"{"cobsv":[{"txid":"t2","status":"ATIVA"}],"cobs":[{"txid":"t1","status":"CONCLUIDA","valor":{"original":"37.00"},"pixCopiaECola":"00020101"}]}"#;
    let charges = get_charges(body).unwrap();
    assert_eq!(charges.len(), 2);
    assert_eq!(charges[0].r#type, "immediate");
    assert_eq!(charges[0].amount.as_deref(), Some("37.00"));
    assert_eq!(charges[0].pix_code.as_deref(), Some("00020101"));
    assert_eq!(charges[1].r#type, "due");
    assert_eq!(charges[1].amount, None);
    assert_eq!(charges[1].pix_code, None);
}

#[test]
fn a_charge_notification_needs_a_list_and_each_charge_is_checked() {
    for body in [
        r"{}",
        r#"{"cobs":null}"#,
        r#"{"cobs":{}}"#,
        r#"{"cobsv":"x"}"#,
    ] {
        assert_eq!(
            get_charges(body).unwrap_err().rule,
            "pixPayment.R8",
            "{body}"
        );
    }
    for body in [
        r#"{"cobs":[{"txid":"t","status":"s","valor":1}]}"#,
        r#"{"cobs":[{"txid":"t","status":"s","valor":{"original":"1"}}]}"#,
        r#"{"cobs":[{"status":"s"}]}"#,
        r#"{"cobs":[{"txid":"t","status":"s"}],"cobsv":[1]}"#,
    ] {
        assert_eq!(
            get_charges(body).unwrap_err().rule,
            "pixPayment.R5",
            "{body}"
        );
    }
}

#[test]
fn each_field_of_a_payment_refund_and_charge_is_checked() {
    let refund = r#"{"id":"1","rtrId":"D","valor":"1.00","horario":{},"status":"S"}"#;
    let without = |name: &str| refund.replace(&format!(r#""{name}":"#), r#""x":"#);
    let refund_bodies = [
        format!(
            r#"{{"pix":[{{"endToEndId":"E","devolucoes":[{}]}}]}}"#,
            without("id")
        ),
        format!(
            r#"{{"pix":[{{"endToEndId":"E","devolucoes":[{}]}}]}}"#,
            without("rtrId")
        ),
        format!(
            r#"{{"pix":[{{"endToEndId":"E","devolucoes":[{}]}}]}}"#,
            without("valor")
        ),
        format!(
            r#"{{"pix":[{{"endToEndId":"E","devolucoes":[{}]}}]}}"#,
            without("status")
        ),
        format!(
            r#"{{"pix":[{{"endToEndId":"E","devolucoes":[{}]}}]}}"#,
            refund.replace("\"status\"", "\"natureza\":1,\"status\"")
        ),
        format!(
            r#"{{"pix":[{{"endToEndId":"E","devolucoes":[{}]}}]}}"#,
            refund.replace("\"horario\":{}", "\"horario\":{\"solicitacao\":1}")
        ),
        format!(
            r#"{{"pix":[{{"endToEndId":"E","devolucoes":[{}]}}]}}"#,
            refund.replace("\"horario\":{}", "\"horario\":{\"liquidacao\":1}")
        ),
        format!(
            r#"{{"pix":[{{"endToEndId":"E","devolucoes":[{}]}}]}}"#,
            refund.replace("\"status\"", "\"motivo\":1,\"status\"")
        ),
        format!(r#"{{"pix":[{{"devolucoes":[{refund}]}}]}}"#),
        r#"{"pix":[{"endToEndId":""}]}"#.to_owned(),
    ];
    for body in refund_bodies {
        assert_eq!(
            get_refunds(&body).unwrap_err().rule,
            "pixPayment.R5",
            "{body}"
        );
    }
    let payment = r#"{"endToEndId":"E","valor":"1.00","horario":"h"}"#;
    let payment_bodies = [
        payment.replace(r#""endToEndId":"E","#, ""),
        payment.replace(r#","valor":"1.00""#, ""),
        payment.replace(r#","horario":"h""#, ""),
        payment.replace(r#""endToEndId":"E""#, r#""endToEndId":"E","txid":1"#),
        payment.replace(r#""endToEndId":"E""#, r#""endToEndId":"E","chave":1"#),
        payment.replace(r#""endToEndId":"E""#, r#""endToEndId":"E","infoPagador":1"#),
    ];
    for item in payment_bodies {
        let body = format!(r#"{{"pix":[{item}]}}"#);
        assert_eq!(
            get_payments(&body).unwrap_err().rule,
            "pixPayment.R5",
            "{body}"
        );
    }
    let charge = r#"{"txid":"t","status":"s","valor":{"original":"1.00"}}"#;
    let charge_bodies = [
        charge.replace(r#""txid":"t","#, ""),
        charge.replace(r#","status":"s""#, ""),
        charge.replace(
            r#""valor":{"original":"1.00"}"#,
            r#""valor":{"original":"1.00"},"pixCopiaECola":1"#,
        ),
    ];
    for item in charge_bodies {
        let body = format!(r#"{{"cobs":[{item}]}}"#);
        assert_eq!(
            get_charges(&body).unwrap_err().rule,
            "pixPayment.R5",
            "{body}"
        );
    }
    assert_eq!(get_refunds("[]").unwrap_err().rule, "pixPayment.R5");
    assert_eq!(get_charges("[]").unwrap_err().rule, "pixPayment.R5");
}
