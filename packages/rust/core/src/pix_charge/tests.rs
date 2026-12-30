use super::*;
use crate::ErrorKind;

const RECEIVER: &str = "cobranca@example.com";
const CNPJ: &str = "11222333000181";

fn immediate() -> ImmediateChargeInput {
    ImmediateChargeInput {
        receiver: RECEIVER.to_owned(),
        amount: "37.00".to_owned(),
        ..Default::default()
    }
}

/// A complete charge with a due date, which the tests change one field at a time.
fn charge() -> DueChargeInput {
    DueChargeInput {
        receiver: RECEIVER.to_owned(),
        amount: "37.00".to_owned(),
        due_date: "2026-07-31".to_owned(),
        payer_tax_id: CNPJ.to_owned(),
        payer_name: "Empresa de Alimentos SA".to_owned(),
        ..Default::default()
    }
}

#[test]
fn an_immediate_charge_is_the_body_of_the_request() {
    let fields = ImmediateChargeInput {
        payer_tax_id: Some(CNPJ.to_owned()),
        payer_name: Some(r#"Ana "Naná" \ Souza"#.to_owned()),
        ..immediate()
    };
    assert_eq!(
        build_immediate(&fields).unwrap(),
        r#"{"calendario":{"expiracao":86400},"devedor":{"cnpj":"11222333000181","nome":"Ana \"Naná\" \\ Souza"},"valor":{"original":"37.00"},"chave":"cobranca@example.com"}"#
    );
}

#[test]
fn a_charge_with_a_due_date_has_the_fine_interest_and_discount() {
    let fields = DueChargeInput {
        fine_type: Some("2".to_owned()),
        fine_value: Some("2".to_owned()),
        interest_type: Some("3".to_owned()),
        interest_value: Some("1".to_owned()),
        discount_type: Some("1".to_owned()),
        discount_value: Some("5.5".to_owned()),
        discount_date: Some("2026-07-20".to_owned()),
        ..charge()
    };
    assert_eq!(
        build_due(&fields).unwrap(),
        r#"{"calendario":{"dataDeVencimento":"2026-07-31","validadeAposVencimento":30},"devedor":{"cnpj":"11222333000181","nome":"Empresa de Alimentos SA"},"valor":{"original":"37.00","multa":{"modalidade":2,"valorPerc":"2.00"},"juros":{"modalidade":3,"valorPerc":"1.00"},"desconto":{"modalidade":1,"descontoDataFixa":[{"data":"2026-07-20","valorPerc":"5.50"}]}},"chave":"cobranca@example.com"}"#
    );
}

#[test]
fn the_default_options_are_the_national_holidays() {
    assert_eq!(
        get_last_payment_date("2026-07-06", 2, &[]).unwrap(),
        "2026-07-08"
    );
}

#[test]
fn an_error_names_the_field_and_the_rule() {
    let fields = DueChargeInput {
        discount_date: Some("2026-07-20".to_owned()),
        ..charge()
    };
    let error = build_due(&fields).unwrap_err();
    assert_eq!(error.kind, ErrorKind::InvalidArgument);
    assert_eq!(error.function, "pixCharge.buildDue");
    assert_eq!(error.field, Some("discountDate"));
    assert_eq!(error.rule, "pixCharge.R15");
}
