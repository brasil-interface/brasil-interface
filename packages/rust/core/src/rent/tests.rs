use super::*;
use crate::ErrorKind;

const FLAT: [&str; 12] = ["0.00"; 12];

/// The flat changes, with `first` as the change of the first month.
fn with_first(first: &str) -> Vec<&str> {
    let mut rates = vec![first];
    rates.extend_from_slice(&FLAT[1..]);
    rates
}

fn refusal(amount: &str, rates: &[&str]) -> Error {
    adjust(amount, rates).expect_err("refused")
}

#[test]
fn multiplies_the_monthly_changes_and_rounds_half_up() {
    let adjusted = adjust("1000.00", &["1"; 12]).unwrap();
    assert_eq!(adjusted.amount, "1126.83");
    assert_eq!(adjusted.factor, "1.12682503");
    assert_eq!(adjust("1.00", &with_first("0.5")).unwrap().amount, "1.01");
}

#[test]
fn rounds_the_rent_half_up_when_the_rounding_carries() {
    // 999.95 times 0.1 is 99.995, which rounds to 100.00 through the limb of the carry.
    let fall = [
        "-90", "0.00", "0.00", "0.00", "0.00", "0.00", "0.00", "0.00", "0.00", "0.00", "0.00",
        "0.00",
    ];
    let adjusted = adjust("999.95", &fall).unwrap();
    assert_eq!(adjusted.amount, "100.00");
    assert_eq!(adjusted.factor, "0.10000000");
}

#[test]
fn lowers_the_rent_when_the_index_falls_and_has_no_floor() {
    assert_eq!(
        adjust("1000.00", &with_first("-10")).unwrap().amount,
        "900.00"
    );
    // A factor that rounds to zero: the rent is zero too.
    let ruin = ["-99.9999999999"; 12];
    let adjusted = adjust("1000.00", &ruin).unwrap();
    assert_eq!(
        (adjusted.amount.as_str(), adjusted.factor.as_str()),
        ("0.00", "0.00000000")
    );
}

#[test]
fn a_rent_of_zero_keeps_the_whole_factor() {
    let adjusted = adjust("0", &["999.9999999999"; 600]).unwrap();
    assert_eq!(adjusted.amount, "0.00");
    assert!(adjusted.factor.len() > 600, "{}", adjusted.factor.len());
}

#[test]
fn refuses_a_change_that_is_not_a_rate_of_the_sgs_form() {
    for rate in [
        "x",
        "",
        "1.",
        ".5",
        "+1",
        "1000",
        "-100",
        "-100.5",
        "1.12345678901",
        "1,5",
        "1\n",
        "١",
    ] {
        let error = refusal("1000.00", &with_first(rate));
        assert_eq!(
            (error.kind, error.rule, error.field),
            (ErrorKind::InvalidArgument, "rent.R2", Some("monthlyRates"))
        );
    }
}

#[test]
fn refuses_fewer_than_12_or_more_than_600_months() {
    for months in [0, 11, 601] {
        let rates = vec!["0.00"; months];
        let error = refusal("1000.00", &rates);
        assert_eq!(
            (error.kind, error.rule),
            (ErrorKind::InvalidArgument, "rent.R3")
        );
    }
}

#[test]
fn refuses_an_amount_that_is_not_in_the_currency_form() {
    for amount in ["x", "1,00", "1.000", "1.", "-1", ""] {
        let error = refusal(amount, &FLAT);
        assert_eq!(
            (error.kind, error.rule),
            (ErrorKind::InvalidInput, "rent.R1")
        );
    }
}

#[test]
fn checks_the_changes_then_the_amount_then_the_limit() {
    assert_eq!(refusal("x", &["x"]).rule, "rent.R2");
    assert_eq!(refusal("x", &[]).rule, "rent.R3");
    assert_eq!(refusal("x", &FLAT).rule, "rent.R1");
}

#[test]
fn refuses_a_rent_of_one_trillion_or_more_today_or_adjusted() {
    for (amount, first) in [("1000000000000.00", "-50"), ("999999999999.99", "0.01")] {
        let error = refusal(amount, &with_first(first));
        assert_eq!((error.kind, error.rule), (ErrorKind::OutOfRange, "rent.R8"));
    }
    let error = refusal(&"1".repeat(30), &FLAT);
    assert_eq!((error.kind, error.rule), (ErrorKind::OutOfRange, "rent.R8"));
}
