//! The access keys of the CT-e and the MDF-e (`cteKey`, `mdfeKey`): the 44-character layout of the
//! NF-e key, a model that decides the emission types, and `build` from the fields. Shared by
//! `cte_key` and `mdfe_key`, which give their rule ids and models in a [`Kind`].

use crate::Error;
use crate::check::{alnum_values, digit_is, mod11_cyclic, note_letters};
use crate::cnpj;
use crate::cpf;
use crate::error::{bad_check_digit, invalid_argument, invalid_input};
use crate::explain::{Outcome, Recorder, Trace};
use crate::norm::{self, Shape, Steps, all_digits, mask};

const LENGTH: usize = 44;
const MASK: &str = "dddd dddd dddd dddd dddd dddd dddd dddd dddd dddd dddd";

/// The 27 IBGE codes of the UFs (`R12`).
const UFS: [&str; 27] = [
    "11", "12", "13", "14", "15", "16", "17", "21", "22", "23", "24", "25", "26", "27", "28", "29",
    "31", "32", "33", "35", "41", "42", "43", "50", "51", "52", "53",
];

/// What tells the two keys apart: the rule ids of the domain, the models with the emission types
/// each takes (`R5`, `R16`), and the first year (`R13`).
pub struct Kind {
    /// Rules `R1` to `R17` of the domain, in order: `rules[n - 1]` is rule `n`.
    pub rules: &'static [&'static str],
    /// Each model with the emission types it takes, one character each.
    pub models: &'static [(&'static str, &'static str)],
    /// The first year of the document.
    pub first_year: u32,
}

impl Kind {
    /// The id of rule `n` of the domain.
    fn rule(&self, n: usize) -> &'static str {
        self.rules.get(n - 1).copied().unwrap_or_default()
    }

    /// The emission types of `model`, or `None` when the kind has no such model (`R5`).
    fn emissions(&self, model: &str) -> Option<&'static str> {
        self.models
            .iter()
            .find(|(m, _)| *m == model)
            .map(|(_, types)| *types)
    }

    /// The shape of a key before its layout: no spaces, 44 characters, digits and upper-case letters.
    fn shape(&self) -> Shape {
        Shape {
            separators: &[' '],
            alnum: true,
            lengths: &[LENGTH],
            rule: self.rule(4),
            steps: Some(Steps {
                symbol: self.rule(2),
                alphabet: self.rule(4),
                length: self.rule(1),
            }),
        }
    }
}

/// Result of [`get_info`] (`R7`, `R8`). `cte_key` and `mdfe_key` name it by their own name.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct KeyInfo {
    /// Positions 1-2: the IBGE code of the UF of the issuer (cUF).
    pub uf: String,
    /// Positions 3-6 (AAMM) as `YYYY-MM`, with the year read as `20AA`.
    pub year_month: String,
    /// Positions 7-20: the issuer CNPJ, which may have letters, or a CPF after three zeros.
    pub issuer: String,
    /// Positions 21-22: the model.
    pub model: String,
    /// Positions 23-25.
    pub series: String,
    /// Positions 26-34.
    pub number: String,
    /// Position 35: the type of emission.
    pub emission_type: String,
    /// Positions 36-43: the numeric code.
    pub numeric_code: String,
    /// Position 44: the check digit (`R6`).
    pub check_digit: String,
}

/// Trim, drop the spaces, fold ASCII case, then check the characters: a symbol gives `R2`, then the
/// length (`R1`), the layout (`R4`) and the model (`R5`). Each error names the rule that failed.
fn canonical(kind: &Kind, function: &'static str, value: &str) -> Result<String, Error> {
    let s = norm::canonical(function, value, &kind.shape())?;
    if !layout_ok(&s) {
        return Err(invalid_input(function, kind.rule(4)));
    }
    if kind.emissions(&s[20..22]).is_none() {
        return Err(invalid_input(function, kind.rule(5)));
    }
    Ok(s)
}

/// R4: positions 1-6 and 19-44 are digits, positions 7-18 digits or upper-case letters.
fn layout_ok(s: &str) -> bool {
    s.bytes().enumerate().all(|(i, b)| {
        let letters_allowed = (6..18).contains(&i);
        b.is_ascii_digit() || (letters_allowed && b.is_ascii_uppercase())
    })
}

/// Whether position 44 is the mod-11 digit of the 43 characters before it (`R6`).
fn holds(kind: &Kind, s: &str, t: &mut impl Trace) -> bool {
    let rule = kind.rule(6);
    let values = alnum_values(s);
    note_letters(t, rule, s);
    let expected = mod11_cyclic(t, rule, 1.., values.get(..LENGTH - 1).unwrap_or(&values));
    digit_is(t, rule, &values, LENGTH, expected)
}

/// The steps of `isValid`, for `brasili explain`.
pub fn explain(kind: &Kind, function: &'static str, value: &str, t: &mut Recorder) -> Outcome {
    let s = canonical(kind, function, value)?;
    let ok = holds(kind, &s, t);
    Ok((s, ok))
}

/// Whether `value` is a key of the kind: the shape of [`canonical`] and the check digit (`R6`).
pub fn is_valid(kind: &Kind, function: &'static str, value: &str) -> bool {
    canonical(kind, function, value).is_ok_and(|s| holds(kind, &s, &mut ()))
}

/// Groups the 44 characters in fours, separated by spaces (`R9`). Checks the shape only.
pub fn format(kind: &Kind, function: &'static str, value: &str) -> Result<String, Error> {
    Ok(mask(MASK, &canonical(kind, function, value)?))
}

/// The 44-character canonical form (`R10`). Checks the shape only.
pub fn parse(kind: &Kind, function: &'static str, value: &str) -> Result<String, Error> {
    canonical(kind, function, value)
}

/// The fields of a valid key (`R6`, `R7`).
pub fn get_info(kind: &Kind, function: &'static str, value: &str) -> Result<KeyInfo, Error> {
    let s = canonical(kind, function, value)?;
    if !holds(kind, &s, &mut ()) {
        return Err(bad_check_digit(function, kind.rule(6)));
    }
    Ok(KeyInfo {
        uf: s[0..2].to_owned(),
        year_month: format!("20{}-{}", &s[2..4], &s[4..6]),
        issuer: s[6..20].to_owned(),
        model: s[20..22].to_owned(),
        series: s[22..25].to_owned(),
        number: s[25..34].to_owned(),
        emission_type: s[34..35].to_owned(),
        numeric_code: s[35..43].to_owned(),
        check_digit: s[43..44].to_owned(),
    })
}

/// Builds a key from its fields, in the order of the key (`R11`), and computes the check digit
/// (`R6`). The first field that breaks its rule gives `invalid_argument`, named by its spec name.
///
/// `fields` is `uf`, `yearMonth`, `issuer`, `model`, `series`, `number`, `emissionType` and
/// `numericCode`. A kind with one model passes that model as `model`.
pub fn build(
    kind: &Kind,
    function: &'static str,
    fields: [(&'static str, &str); 8],
) -> Result<String, Error> {
    let model = fields[3].1;
    let mut body = String::with_capacity(LENGTH - 1);
    for (name, value) in fields {
        let (rule, part) = match name {
            "uf" => (12, uf(value)),
            "yearMonth" => (13, year_month(value, kind.first_year)),
            "issuer" => (14, issuer(value)),
            "model" => (5, kind.emissions(value).map(|_| value.to_owned())),
            "series" => (15, series(value)),
            "number" => (15, number(value)),
            "emissionType" => (
                16,
                kind.emissions(model)
                    .filter(|types| value.len() == 1 && types.contains(value))
                    .map(|_| value.to_owned()),
            ),
            _ => (17, numeric_code(value)),
        };
        let part = part.ok_or_else(|| {
            invalid_argument(
                function,
                name,
                kind.rule(rule),
                "a field is outside its rule",
            )
        })?;
        body.push_str(&part);
    }
    let check = mod11_cyclic(&mut (), kind.rule(6), 1.., &alnum_values(&body));
    body.push_str(&check.to_string());
    Ok(body)
}

/// R12: one of the 27 IBGE codes of the UFs.
fn uf(value: &str) -> Option<String> {
    UFS.contains(&value).then(|| value.to_owned())
}

/// R13: `YYYY-MM`, with the year from `first_year` to 2099 and the month from 01 to 12. Gives the
/// AAMM of the key.
fn year_month(value: &str, first_year: u32) -> Option<String> {
    let (year, month) = value.split_once('-')?;
    let well_formed = year.len() == 4 && month.len() == 2 && all_digits(year) && all_digits(month);
    let year_ok =
        well_formed && year.starts_with("20") && year.parse::<u32>().is_ok_and(|y| y >= first_year);
    let month_ok = well_formed && month.parse::<u32>().is_ok_and(|m| (1..=12).contains(&m));
    (year_ok && month_ok).then(|| format!("{}{month}", &year[2..]))
}

/// R14: a CNPJ that is not all zeros, or a CPF, which takes three zeros on the left. The CNPJ is
/// tried first; a CPF already padded to 14 digits is accepted too.
fn issuer(value: &str) -> Option<String> {
    if cnpj::is_valid(value) {
        return cnpj::parse(value)
            .ok()
            .filter(|company| company.bytes().any(|b| b != b'0'));
    }
    let person = match value.strip_prefix("000") {
        Some(rest) if value.len() == 14 && all_digits(value) => rest,
        _ => value,
    };
    if !cpf::is_valid(person) {
        return None;
    }
    cpf::parse(person).ok().map(|p| format!("000{p}"))
}

/// R15: one to three digits, padded with zeros on the left to three.
fn series(value: &str) -> Option<String> {
    ((1..=3).contains(&value.len()) && all_digits(value)).then(|| format!("{value:0>3}"))
}

/// R15: one to nine digits, not zero, padded with zeros on the left to nine.
fn number(value: &str) -> Option<String> {
    let not_zero = value.bytes().any(|b| b != b'0');
    ((1..=9).contains(&value.len()) && all_digits(value) && not_zero)
        .then(|| format!("{value:0>9}"))
}

/// R17: exactly eight digits.
fn numeric_code(value: &str) -> Option<String> {
    (value.len() == 8 && all_digits(value)).then(|| value.to_owned())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{cte_key, mdfe_key};

    const CTE: &str = "35260747300005000101570010000000011000000010";
    const MDFE: &str = "35260747300005000101580010000000011000000014";
    const NFE: &str = "35260747300005000101550010000000011000000013";

    /// The public functions of one area, with its own key and the key of the other area.
    struct Area {
        domain: &'static str,
        model: &'static str,
        key: &'static str,
        other: &'static str,
        is_valid: fn(&str) -> bool,
        format: fn(&str) -> Result<String, Error>,
        parse: fn(&str) -> Result<String, Error>,
        get_info: fn(&str) -> Result<KeyInfo, Error>,
        explain: fn(&str, &mut Recorder) -> Outcome,
    }

    const AREAS: [Area; 2] = [
        Area {
            domain: "cteKey",
            model: "57",
            key: CTE,
            other: MDFE,
            is_valid: cte_key::is_valid,
            format: cte_key::format,
            parse: cte_key::parse,
            get_info: cte_key::get_info,
            explain: cte_key::explain,
        },
        Area {
            domain: "mdfeKey",
            model: "58",
            key: MDFE,
            other: CTE,
            is_valid: mdfe_key::is_valid,
            format: mdfe_key::format,
            parse: mdfe_key::parse,
            get_info: mdfe_key::get_info,
            explain: mdfe_key::explain,
        },
    ];

    /// The key with its check digit changed to 9.
    fn wrong_digit(key: &str) -> String {
        format!("{}9", &key[..43])
    }

    /// The characters in groups of four, separated by a space.
    fn grouped(s: &str) -> String {
        s.as_bytes()
            .chunks(4)
            .map(|c| std::str::from_utf8(c).unwrap_or_default())
            .collect::<Vec<_>>()
            .join(" ")
    }

    #[test]
    fn accepts_its_own_key_and_refuses_a_wrong_digit_another_model_and_a_bad_shape() {
        for area in &AREAS {
            assert!((area.is_valid)(area.key));
            assert!(!(area.is_valid)(&wrong_digit(area.key)));
            assert!(!(area.is_valid)(area.other));
            assert!(!(area.is_valid)(NFE));
            assert!(!(area.is_valid)(""));
            assert!(!(area.is_valid)(&"1".repeat(257)));
        }
    }

    #[test]
    fn formats_and_parses_without_checking_the_digit() {
        for area in &AREAS {
            let wrong = wrong_digit(area.key);
            assert_eq!((area.format)(&wrong).unwrap(), grouped(&wrong));
            let spaced = format!(" {} ", grouped(&wrong));
            assert_eq!((area.parse)(&spaced).unwrap(), wrong);
            assert!((area.format)("").is_err());
        }
    }

    #[test]
    fn names_the_rule_a_bad_shape_breaks() {
        for area in &AREAS {
            let cases = [
                (area.key[1..].to_owned(), "R1"),
                ("1".repeat(257), "R1"),
                (area.key.replace("3526", "35-26"), "R2"),
                (format!("A{}", &area.key[1..]), "R4"),
                (NFE.to_owned(), "R5"),
            ];
            for (value, rule) in cases {
                let error = (area.parse)(&value).unwrap_err();
                assert_eq!(error.kind.as_str(), "invalid_input", "{value}");
                assert_eq!(error.function, format!("{}.parse", area.domain));
                assert_eq!(error.rule, format!("{}.{rule}", area.domain), "{value}");
            }
        }
    }

    #[test]
    fn reads_the_fields_of_a_valid_key_only() {
        for area in &AREAS {
            let info = KeyInfo {
                uf: "35".into(),
                year_month: "2026-07".into(),
                issuer: "47300005000101".into(),
                model: area.model.into(),
                series: "001".into(),
                number: "000000001".into(),
                emission_type: "1".into(),
                numeric_code: "00000001".into(),
                check_digit: area.key[43..].into(),
            };
            assert_eq!((area.get_info)(area.key).unwrap(), info);
            assert!((area.get_info)("").is_err());
            let error = (area.get_info)(&wrong_digit(area.key)).unwrap_err();
            assert_eq!(error.kind.as_str(), "invalid_check_digit");
            assert_eq!(error.rule, format!("{}.R6", area.domain));
        }
    }

    #[test]
    fn explains_the_check_digit_of_each_key() {
        for area in &AREAS {
            let mut recorder = Recorder::default();
            let explained = (area.explain)(area.key, &mut recorder).unwrap();
            assert_eq!(explained, (area.key.to_owned(), true));
            let wrong = (area.explain)(&wrong_digit(area.key), &mut Recorder::default());
            assert!(!wrong.unwrap().1);
            assert!((area.explain)("", &mut Recorder::default()).is_err());
        }
    }

    fn cte_fields() -> cte_key::CteKeyInput {
        cte_key::CteKeyInput {
            uf: "35".into(),
            year_month: "2026-07".into(),
            issuer: "47300005000101".into(),
            model: "57".into(),
            series: "1".into(),
            number: "1".into(),
            emission_type: "1".into(),
            numeric_code: "00000001".into(),
        }
    }

    fn mdfe_fields() -> mdfe_key::MdfeKeyInput {
        mdfe_key::MdfeKeyInput {
            uf: "35".into(),
            year_month: "2026-07".into(),
            issuer: "47300005000101".into(),
            series: "1".into(),
            number: "1".into(),
            emission_type: "1".into(),
            numeric_code: "00000001".into(),
        }
    }

    /// `cte_fields` with the field of this spec name replaced.
    fn cte_with(field: &str, value: &str) -> cte_key::CteKeyInput {
        let mut fields = cte_fields();
        let slot = match field {
            "uf" => &mut fields.uf,
            "yearMonth" => &mut fields.year_month,
            "issuer" => &mut fields.issuer,
            "model" => &mut fields.model,
            "series" => &mut fields.series,
            "number" => &mut fields.number,
            "emissionType" => &mut fields.emission_type,
            _ => &mut fields.numeric_code,
        };
        *slot = value.to_owned();
        fields
    }

    #[test]
    fn builds_the_key_from_its_fields_and_pads_them() {
        assert_eq!(cte_key::build(&cte_fields()).unwrap(), CTE);
        assert_eq!(mdfe_key::build(&mdfe_fields()).unwrap(), MDFE);
    }

    #[test]
    fn takes_a_cnpj_or_a_cpf_as_the_issuer() {
        for (issuer, expected) in [
            ("47.300.005/0001-01", "47300005000101"),
            ("12.abc.345/01de-35", "12ABC34501DE35"),
            ("172.868.097-25", "00017286809725"),
            ("00017286809725", "00017286809725"),
            // A CPF that starts with three zeros itself.
            ("00012345601", "00000012345601"),
        ] {
            let fields = cte_key::CteKeyInput {
                issuer: issuer.into(),
                ..cte_fields()
            };
            let info = cte_key::get_info(&cte_key::build(&fields).unwrap()).unwrap();
            assert_eq!(info.issuer, expected, "{issuer}");
        }
    }

    #[test]
    fn refuses_the_first_field_that_breaks_its_rule() {
        for (field, value, rule) in [
            ("uf", "20", "R12"),
            ("yearMonth", "2008-12", "R13"),
            ("yearMonth", "2026-13", "R13"),
            ("yearMonth", "2026-7", "R13"),
            ("yearMonth", "202607", "R13"),
            ("issuer", "00000000000000", "R14"),
            ("issuer", "00117286809725", "R14"),
            ("model", "55", "R5"),
            ("series", "1000", "R15"),
            ("number", "000", "R15"),
            ("emissionType", "2", "R16"),
            ("emissionType", "13", "R16"),
            ("numericCode", "1", "R17"),
        ] {
            let error = cte_key::build(&cte_with(field, value)).unwrap_err();
            assert_eq!(error.kind.as_str(), "invalid_argument", "{field}");
            assert_eq!(error.rule, format!("cteKey.{rule}"), "{field}");
            assert_eq!(error.field, Some(field));
        }
    }

    #[test]
    fn names_the_first_wrong_mdfe_field() {
        let number = mdfe_key::MdfeKeyInput {
            number: "0".into(),
            numeric_code: "x".into(),
            ..mdfe_fields()
        };
        let error = mdfe_key::build(&number).unwrap_err();
        assert_eq!((error.rule, error.field), ("mdfeKey.R15", Some("number")));
        let year = mdfe_key::MdfeKeyInput {
            year_month: "2011-12".into(),
            ..mdfe_fields()
        };
        assert_eq!(mdfe_key::build(&year).unwrap_err().rule, "mdfeKey.R13");
    }
}
