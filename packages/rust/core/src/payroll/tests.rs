use super::*;
use crate::ErrorKind;

#[test]
fn parses_and_formats_cents() {
    assert_eq!(parse_cents("f", "x", "0").unwrap(), 0);
    assert_eq!(parse_cents("f", "x", "0.5").unwrap(), 50);
    assert_eq!(parse_cents("f", "x", "0.05").unwrap(), 5);
    assert_eq!(parse_cents("f", "x", "1621.00").unwrap(), 162_100);
    assert_eq!(
        parse_cents("f", "x", "999999999999999.99").unwrap(),
        99_999_999_999_999_999
    );
    for bad in [
        "",
        "00",
        "01",
        "-1.00",
        "+1.00",
        "1.",
        ".5",
        "1.234",
        "1000000000000000",
        "1,00",
        "abc",
    ] {
        let err = parse_cents("f", "grossSalary", bad).unwrap_err();
        assert_eq!(err.kind, ErrorKind::InvalidArgument, "{bad}");
        assert_eq!(err.rule, "payroll.R1", "{bad}");
        assert_eq!(err.field, Some("grossSalary"), "{bad}");
    }
    assert_eq!(format_cents(0), "0.00");
    assert_eq!(format_cents(5), "0.05");
}

#[test]
fn validates_month_format() {
    assert_eq!(parse_month("f", "2026-01").unwrap(), "2026-01");
    assert_eq!(parse_month("f", "2026-12").unwrap(), "2026-12");
    for bad in ["", "2026-00", "2026-13", "26-01", "2026-1", "2026/01"] {
        let err = parse_month("f", bad).unwrap_err();
        assert_eq!(err.kind, ErrorKind::InvalidArgument, "{bad}");
        assert_eq!(err.rule, "payroll.R2", "{bad}");
        assert_eq!(err.field, Some("month"), "{bad}");
    }
}

#[test]
fn calculates_inss_across_brackets_and_errors() {
    let zero = calculate_inss(&InssInput {
        gross_salary: "0.00".to_owned(),
        month: "2026-06".to_owned(),
    })
    .unwrap();
    assert_eq!(zero.contribution, "0.00");
    assert_eq!(zero.contribution_base, "0.00");
    assert_eq!(zero.ceiling, "8475.55");
    assert_eq!(zero.effective_rate, "0.00");
    assert_eq!(zero.act, "Portaria Interministerial MPS/MF nº 13/2026");

    let min = calculate_inss(&InssInput {
        gross_salary: "1621.00".to_owned(),
        month: "2026-01".to_owned(),
    })
    .unwrap();
    assert_eq!(min.contribution, "121.57");
    assert_eq!(min.effective_rate, "7.50");

    let mid = calculate_inss(&InssInput {
        gross_salary: "6000.00".to_owned(),
        month: "2026-06".to_owned(),
    })
    .unwrap();
    assert_eq!(mid.contribution, "641.50");
    assert_eq!(mid.effective_rate, "10.69");

    let cap = calculate_inss(&InssInput {
        gross_salary: "10000.00".to_owned(),
        month: "2026-12".to_owned(),
    })
    .unwrap();
    assert_eq!(cap.contribution, "988.07");
    assert_eq!(cap.contribution_base, "8475.55");
    assert_eq!(cap.effective_rate, "9.88");

    let err = calculate_inss(&InssInput {
        gross_salary: "5000.00".to_owned(),
        month: "2027-01".to_owned(),
    })
    .unwrap_err();
    assert_eq!(err.kind, ErrorKind::OutOfRange);
    assert_eq!(err.rule, "payroll.R3");
}

#[test]
fn calculates_irpf_reduction_and_deductions() {
    let zero_tax = calculate_irpf(&IrpfInput {
        gross_salary: "5000.00".to_owned(),
        month: "2026-06".to_owned(),
        inss: None,
        dependents: None,
        alimony: None,
        other_deductions: None,
    })
    .unwrap();
    assert_eq!(zero_tax.tax, "0.00");
    assert_eq!(zero_tax.tax_before_reduction, "312.89");
    assert_eq!(zero_tax.reduction, "312.89");
    assert_eq!(zero_tax.taxable_base, "4392.80");
    assert_eq!(zero_tax.deduction_used, "607.20");
    assert!(zero_tax.used_simplified);

    let fade = calculate_irpf(&IrpfInput {
        gross_salary: "6000.00".to_owned(),
        month: "2026-06".to_owned(),
        inss: None,
        dependents: None,
        alimony: None,
        other_deductions: None,
    })
    .unwrap();
    assert_eq!(fade.tax, "385.11");
    assert_eq!(fade.tax_before_reduction, "564.86");
    assert_eq!(fade.reduction, "179.75");
    assert_eq!(fade.taxable_base, "5358.50");
    assert_eq!(fade.deduction_used, "641.50");
    assert!(!fade.used_simplified);

    let high = calculate_irpf(&IrpfInput {
        gross_salary: "10000.00".to_owned(),
        month: "2026-06".to_owned(),
        inss: None,
        dependents: None,
        alimony: None,
        other_deductions: None,
    })
    .unwrap();
    assert_eq!(high.tax, "1569.55");
    assert_eq!(high.reduction, "0.00");

    let fade_7000 = calculate_irpf(&IrpfInput {
        gross_salary: "7000.00".to_owned(),
        month: "2026-06".to_owned(),
        inss: None,
        dependents: None,
        alimony: None,
        other_deductions: None,
    })
    .unwrap();
    assert_eq!(fade_7000.reduction, "46.60");

    let fade_end = calculate_irpf(&IrpfInput {
        gross_salary: "7350.00".to_owned(),
        month: "2026-06".to_owned(),
        inss: None,
        dependents: None,
        alimony: None,
        other_deductions: None,
    })
    .unwrap();
    assert_eq!(fade_end.reduction, "0.00");

    let with_deps = calculate_irpf(&IrpfInput {
        gross_salary: "5000.00".to_owned(),
        month: "2026-06".to_owned(),
        inss: Some("500.00".to_owned()),
        dependents: Some(2),
        alimony: Some("100.00".to_owned()),
        other_deductions: Some("50.00".to_owned()),
    })
    .unwrap();
    assert_eq!(with_deps.deduction_used, "1029.18");
    assert!(!with_deps.used_simplified);

    let err = calculate_irpf(&IrpfInput {
        gross_salary: "5000.00".to_owned(),
        month: "2026-06".to_owned(),
        inss: None,
        dependents: Some(-1),
        alimony: None,
        other_deductions: None,
    })
    .unwrap_err();
    assert_eq!(err.kind, ErrorKind::InvalidArgument);
    assert_eq!(err.rule, "payroll.R5");
    assert_eq!(err.field, Some("dependents"));

    let out = calculate_irpf(&IrpfInput {
        gross_salary: "5000.00".to_owned(),
        month: "2027-01".to_owned(),
        inss: Some("500.00".to_owned()),
        dependents: None,
        alimony: None,
        other_deductions: None,
    })
    .unwrap_err();
    assert_eq!(out.kind, ErrorKind::OutOfRange);
    assert_eq!(out.rule, "payroll.R3");
}

#[test]
fn validates_irpf_inputs_before_table_lookup() {
    let bad_dep_before_table = calculate_irpf(&IrpfInput {
        gross_salary: "5000.00".to_owned(),
        month: "2027-01".to_owned(),
        inss: None,
        dependents: Some(-1),
        alimony: None,
        other_deductions: None,
    })
    .unwrap_err();
    assert_eq!(bad_dep_before_table.kind, ErrorKind::InvalidArgument);
    assert_eq!(bad_dep_before_table.function, "payroll.calculateIrpf");
    assert_eq!(bad_dep_before_table.field, Some("dependents"));

    let bad_alimony_before_table = calculate_irpf(&IrpfInput {
        gross_salary: "5000.00".to_owned(),
        month: "2027-01".to_owned(),
        inss: None,
        dependents: None,
        alimony: Some("-1".to_owned()),
        other_deductions: None,
    })
    .unwrap_err();
    assert_eq!(bad_alimony_before_table.kind, ErrorKind::InvalidArgument);
    assert_eq!(bad_alimony_before_table.function, "payroll.calculateIrpf");
    assert_eq!(bad_alimony_before_table.field, Some("alimony"));

    let bad_other_before_table = calculate_irpf(&IrpfInput {
        gross_salary: "5000.00".to_owned(),
        month: "2027-01".to_owned(),
        inss: None,
        dependents: None,
        alimony: None,
        other_deductions: Some("-1".to_owned()),
    })
    .unwrap_err();
    assert_eq!(bad_other_before_table.kind, ErrorKind::InvalidArgument);
    assert_eq!(bad_other_before_table.function, "payroll.calculateIrpf");
    assert_eq!(bad_other_before_table.field, Some("otherDeductions"));
}

#[test]
fn calculates_fgts_and_salary() {
    let std_fgts = calculate_fgts(&FgtsInput {
        gross_salary: "6000.00".to_owned(),
        category: None,
    })
    .unwrap();
    assert_eq!(std_fgts.deposit, "480.00");
    assert_eq!(std_fgts.rate, "8.00");

    let appr = calculate_fgts(&FgtsInput {
        gross_salary: "1621.00".to_owned(),
        category: Some("apprentice".to_owned()),
    })
    .unwrap();
    assert_eq!(appr.deposit, "32.42");
    assert_eq!(appr.rate, "2.00");

    let bad_cat = calculate_fgts(&FgtsInput {
        gross_salary: "1621.00".to_owned(),
        category: Some("unknown".to_owned()),
    })
    .unwrap_err();
    assert_eq!(bad_cat.kind, ErrorKind::InvalidArgument);
    assert_eq!(bad_cat.rule, "payroll.R6");
    assert_eq!(bad_cat.field, Some("category"));

    let salary = calculate_salary(&SalaryInput {
        gross_salary: "6000.00".to_owned(),
        month: "2026-06".to_owned(),
        dependents: None,
        alimony: None,
        other_deductions: None,
        fgts_category: None,
    })
    .unwrap();
    assert_eq!(salary.gross_salary, "6000.00");
    assert_eq!(salary.inss, "641.50");
    assert_eq!(salary.irpf, "385.11");
    assert_eq!(salary.net_salary, "4973.39");
    assert_eq!(salary.fgts, "480.00");

    let salary_oor = calculate_salary(&SalaryInput {
        gross_salary: "6000.00".to_owned(),
        month: "2027-01".to_owned(),
        dependents: None,
        alimony: None,
        other_deductions: None,
        fgts_category: None,
    })
    .unwrap_err();
    assert_eq!(salary_oor.kind, ErrorKind::OutOfRange);
    assert_eq!(salary_oor.function, "payroll.calculateSalary");
    assert_eq!(salary_oor.rule, "payroll.R3");

    let salary_dep = calculate_salary(&SalaryInput {
        gross_salary: "6000.00".to_owned(),
        month: "2027-01".to_owned(),
        dependents: Some(-1),
        alimony: None,
        other_deductions: None,
        fgts_category: None,
    })
    .unwrap_err();
    assert_eq!(salary_dep.kind, ErrorKind::InvalidArgument);
    assert_eq!(salary_dep.function, "payroll.calculateSalary");
    assert_eq!(salary_dep.field, Some("dependents"));

    let salary_cat = calculate_salary(&SalaryInput {
        gross_salary: "6000.00".to_owned(),
        month: "2027-01".to_owned(),
        dependents: None,
        alimony: None,
        other_deductions: None,
        fgts_category: Some("unknown".to_owned()),
    })
    .unwrap_err();
    assert_eq!(salary_cat.kind, ErrorKind::InvalidArgument);
    assert_eq!(salary_cat.function, "payroll.calculateSalary");
    assert_eq!(salary_cat.rule, "payroll.R6");
    assert_eq!(salary_cat.field, Some("fgtsCategory"));
}

#[test]
fn handles_large_values_without_overflow() {
    let res = calculate_salary(&SalaryInput {
        gross_salary: "999999999999999.99".to_owned(),
        month: "2026-06".to_owned(),
        dependents: Some(1_000_000),
        alimony: Some("100.00".to_owned()),
        other_deductions: None,
        fgts_category: Some("standard".to_owned()),
    })
    .unwrap();
    assert_eq!(res.inss, "988.07");
    assert_eq!(res.fgts, "79999999999999.99");
}

#[test]
fn covers_remaining_error_paths() {
    assert_eq!(
        calculate_inss(&InssInput {
            gross_salary: "bad".to_owned(),
            month: "2026-06".to_owned(),
        })
        .unwrap_err()
        .kind,
        ErrorKind::InvalidArgument
    );
    assert_eq!(
        calculate_irpf(&IrpfInput {
            gross_salary: "bad".to_owned(),
            month: "2026-06".to_owned(),
            inss: None,
            dependents: None,
            alimony: None,
            other_deductions: None,
        })
        .unwrap_err()
        .kind,
        ErrorKind::InvalidArgument
    );
    assert_eq!(
        calculate_fgts(&FgtsInput {
            gross_salary: "bad".to_owned(),
            category: None,
        })
        .unwrap_err()
        .kind,
        ErrorKind::InvalidArgument
    );
    assert_eq!(
        calculate_salary(&SalaryInput {
            gross_salary: "bad".to_owned(),
            month: "2026-06".to_owned(),
            dependents: None,
            alimony: None,
            other_deductions: None,
            fgts_category: None,
        })
        .unwrap_err()
        .kind,
        ErrorKind::InvalidArgument
    );
    assert_eq!(
        calculate_inss(&InssInput {
            gross_salary: "1000.00".to_owned(),
            month: "2026-13".to_owned(),
        })
        .unwrap_err()
        .kind,
        ErrorKind::InvalidArgument
    );
    assert_eq!(
        calculate_irpf(&IrpfInput {
            gross_salary: "1000.00".to_owned(),
            month: "2026-13".to_owned(),
            inss: None,
            dependents: None,
            alimony: None,
            other_deductions: None,
        })
        .unwrap_err()
        .kind,
        ErrorKind::InvalidArgument
    );
    assert_eq!(
        calculate_irpf(&IrpfInput {
            gross_salary: "1000.00".to_owned(),
            month: "2026-06".to_owned(),
            inss: Some("bad".to_owned()),
            dependents: None,
            alimony: None,
            other_deductions: None,
        })
        .unwrap_err()
        .kind,
        ErrorKind::InvalidArgument
    );
    assert_eq!(
        calculate_irpf(&IrpfInput {
            gross_salary: "1000.00".to_owned(),
            month: "2027-01".to_owned(),
            inss: None,
            dependents: None,
            alimony: None,
            other_deductions: None,
        })
        .unwrap_err()
        .kind,
        ErrorKind::OutOfRange
    );
}

#[test]
fn covers_remaining_salary_error_paths() {
    assert_eq!(
        calculate_salary(&SalaryInput {
            gross_salary: "1000.00".to_owned(),
            month: "2026-13".to_owned(),
            dependents: None,
            alimony: None,
            other_deductions: None,
            fgts_category: None,
        })
        .unwrap_err()
        .kind,
        ErrorKind::InvalidArgument
    );
    assert_eq!(
        calculate_salary(&SalaryInput {
            gross_salary: "1000.00".to_owned(),
            month: "2026-06".to_owned(),
            dependents: None,
            alimony: Some("bad".to_owned()),
            other_deductions: None,
            fgts_category: None,
        })
        .unwrap_err()
        .kind,
        ErrorKind::InvalidArgument
    );
    assert_eq!(
        calculate_salary(&SalaryInput {
            gross_salary: "1000.00".to_owned(),
            month: "2026-06".to_owned(),
            dependents: None,
            alimony: None,
            other_deductions: Some("bad".to_owned()),
            fgts_category: None,
        })
        .unwrap_err()
        .kind,
        ErrorKind::InvalidArgument
    );
}
