use super::*;
use crate::ErrorKind;

fn federal() -> GetUrgentCriminalDueDateOptions {
    GetUrgentCriminalDueDateOptions {
        federal_court: true,
        ..Default::default()
    }
}

#[test]
fn counts_court_business_days_in_a_civil_deadline() {
    assert_eq!(
        get_civil_due_date("2026-03-02", 15, &[]).unwrap(),
        "2026-03-23"
    );
    let twice = ["2026-03-19", "2026-03-19"];
    assert_eq!(
        get_civil_due_date("2026-03-02", 15, &twice).unwrap(),
        "2026-03-24"
    );
    let sp = GetCivilDueDateOptions {
        uf: Some("SP".to_owned()),
        ..Default::default()
    };
    assert_eq!(
        get_civil_due_date_with("2026-07-08", 1, &[], sp).unwrap(),
        "2026-07-10"
    );
}

#[test]
fn suspends_the_count_from_20_december_to_20_january() {
    assert_eq!(
        get_civil_due_date("2025-12-19", 5, &[]).unwrap(),
        "2026-01-27"
    );
    assert_eq!(
        get_criminal_due_date("2025-12-17", 5, &[]).unwrap(),
        "2026-01-23"
    );
    // The urgent criminal deadline counts through the recess.
    assert_eq!(
        get_urgent_criminal_due_date("2025-12-17", 5, &[]).unwrap(),
        "2025-12-22"
    );
}

#[test]
fn adds_the_holidays_of_the_federal_courts() {
    // Carnival Monday, Holy Week, 11 August, 1 and 2 November, 20 December to 6 January.
    for (date, day_after, court_day) in [
        ("2026-02-13", "2026-02-16", "2026-02-18"),
        ("2026-03-31", "2026-04-01", "2026-04-06"),
        ("2026-08-10", "2026-08-11", "2026-08-12"),
        ("2027-10-29", "2027-11-01", "2027-11-03"),
        ("2026-12-18", "2026-12-21", "2027-01-07"),
    ] {
        assert_eq!(
            get_urgent_criminal_due_date(date, 1, &[]).unwrap(),
            day_after
        );
        assert_eq!(
            get_urgent_criminal_due_date_with(date, 1, &[], federal()).unwrap(),
            court_day
        );
    }
}

#[test]
fn moves_a_criminal_or_administrative_due_day_that_is_not_a_business_day() {
    assert_eq!(
        get_criminal_due_date("2026-03-05", 3, &[]).unwrap(),
        "2026-03-09"
    );
    assert_eq!(
        get_administrative_due_date("2026-04-11", 10, &[]).unwrap(),
        "2026-04-22"
    );
    let closed = ["2026-03-12"];
    assert_eq!(
        get_administrative_due_date("2026-03-02", 10, &closed).unwrap(),
        "2026-03-13"
    );
}

/// The four functions called alike, with `uf` as their option: each name and its result.
fn each(
    date: &str,
    days: i64,
    closed: &[&str],
    uf: Option<&str>,
) -> [(&'static str, Result<String, Error>); 4] {
    let uf = uf.map(str::to_owned);
    [
        (
            "legalDeadline.getCivilDueDate",
            get_civil_due_date_with(
                date,
                days,
                closed,
                GetCivilDueDateOptions {
                    uf: uf.clone(),
                    ..Default::default()
                },
            ),
        ),
        (
            "legalDeadline.getCriminalDueDate",
            get_criminal_due_date_with(
                date,
                days,
                closed,
                GetCriminalDueDateOptions {
                    uf: uf.clone(),
                    ..Default::default()
                },
            ),
        ),
        (
            "legalDeadline.getUrgentCriminalDueDate",
            get_urgent_criminal_due_date_with(
                date,
                days,
                closed,
                GetUrgentCriminalDueDateOptions {
                    uf: uf.clone(),
                    ..Default::default()
                },
            ),
        ),
        (
            "legalDeadline.getAdministrativeDueDate",
            get_administrative_due_date_with(
                date,
                days,
                closed,
                GetAdministrativeDueDateOptions { uf },
            ),
        ),
    ]
}

#[test]
fn checks_the_uf_days_closed_days_and_date_in_that_order() {
    for (name, result) in each("x", 0, &[], Some("XX")) {
        let error = result.unwrap_err();
        assert_eq!((error.function, error.rule), (name, "C-NORM-9"));
        assert_eq!(error.field, Some("uf"));
    }
    for (name, result) in each("x", 1, &[], Some("ES")) {
        let error = result.unwrap_err();
        assert_eq!((error.function, error.kind), (name, ErrorKind::Unsupported));
        assert_eq!(error.rule, "legalDeadline.R9");
    }
    for days in [0, -1] {
        for (name, result) in each("x", days, &[], None) {
            let error = result.unwrap_err();
            assert_eq!((error.function, error.rule), (name, "legalDeadline.R2"));
            assert_eq!(error.field, Some("days"));
        }
    }
    // A hole in a list is no date, and neither is an empty item.
    for closed in [vec!["2026-02-30"], vec![""], vec!["2026-03-02", "x"]] {
        for (name, result) in each("x", 1, &closed, None) {
            let error = result.unwrap_err();
            assert_eq!((error.function, error.rule), (name, "legalDeadline.R3"));
            assert_eq!(error.field, Some("closedDays"));
        }
    }
    for (name, result) in each("2026-02-30", 1, &[], None) {
        let error = result.unwrap_err();
        assert_eq!(
            (error.function, error.kind),
            (name, ErrorKind::InvalidInput)
        );
        assert_eq!(error.rule, "legalDeadline.R1");
    }
}

#[test]
fn refuses_a_due_day_after_9999_12_31_at_once_for_a_huge_count() {
    for days in [1, i64::MAX] {
        for error in [
            get_civil_due_date("9999-12-31", days, &[]).unwrap_err(),
            get_criminal_due_date("9999-12-31", days, &[]).unwrap_err(),
            get_urgent_criminal_due_date("9999-12-31", days, &[]).unwrap_err(),
            get_administrative_due_date("9999-12-31", days, &[]).unwrap_err(),
        ] {
            assert_eq!(error.kind, ErrorKind::OutOfRange);
            assert_eq!(error.rule, "legalDeadline.R14");
        }
    }
    assert_eq!(
        get_administrative_due_date("9999-12-30", 1, &[]).unwrap(),
        "9999-12-31"
    );
    // 2,213,739 days fit in the calendar when they start on its first day.
    assert_eq!(
        get_administrative_due_date("0001-01-01", 2_213_739, &[]).unwrap(),
        "6062-01-05"
    );
}
