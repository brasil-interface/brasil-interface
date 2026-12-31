//! The check digits of a CNPJ (`cnpj.R7`), a CPF and an NF-e key: this crate does not depend on the core one.

use crate::text::{is_digits, within_cap};

/// The 14 characters of a valid CNPJ, letters included.
pub fn cnpj_of(value: &str) -> Option<String> {
    let text = bare(value, " ./-")?;
    let (body, digits) = text.split_at_checked(12)?;
    (is_alphanumeric(body) && is_digits(digits, 2) && digits_match(&text, 2, 8)).then_some(text)
}

/// The 11 digits of a valid CPF. Eleven equal digits are no CPF.
pub fn cpf_of(value: &str) -> Option<String> {
    let text = bare(value, " .-")?;
    let first = text.chars().next()?;
    (is_digits(&text, 11) && text.chars().any(|c| c != first) && digits_match(&text, 2, 10))
        .then_some(text)
}

/// The 44 characters of a valid NF-e key, of any model.
pub fn nfe_key_of(value: &str) -> Option<String> {
    let text = bare(value, " ")?;
    (has_key_shape(&text) && digits_match(&text, 1, 8)).then_some(text)
}

/// Whether a text is 6 digits, 12 digits or capital letters, and 26 digits (`receivedInvoice.R8`).
pub fn has_key_shape(text: &str) -> bool {
    text.split_at_checked(6).is_some_and(|(start, rest)| {
        rest.split_at_checked(12).is_some_and(|(issuer, end)| {
            is_digits(start, 6) && is_alphanumeric(issuer) && is_digits(end, 26)
        })
    })
}

fn is_alphanumeric(text: &str) -> bool {
    text.bytes()
        .all(|b| b.is_ascii_digit() || b.is_ascii_uppercase())
}

/// The value without its mask, in capital letters, or none when it is too long (C-NORM-8).
fn bare(value: &str, separators: &str) -> Option<String> {
    let kept = value.trim().chars().filter(|c| !separators.contains(*c));
    within_cap(value).then(|| kept.map(|c| c.to_ascii_uppercase()).collect())
}

/// Whether the last `count` characters are the check digits of what comes before each.
fn digits_match(text: &str, count: usize, cycle: usize) -> bool {
    let bytes = text.as_bytes();
    (bytes.len() - count..bytes.len()).all(|at| {
        bytes
            .split_at_checked(at)
            .is_some_and(|(body, rest)| rest.first() == Some(&check_digit(body, cycle)))
    })
}

/// The mod-11 digit. The weights start at 2 on the right, and again after `cycle`.
fn check_digit(body: &[u8], cycle: usize) -> u8 {
    let weights = (2..12).take(cycle).cycle();
    let total: u32 = body
        .iter()
        .rev()
        .zip(weights)
        .map(|(b, weight)| u32::from(b - b'0') * weight)
        .sum();
    match u8::try_from(total % 11) {
        Ok(rest @ 2..) => b'0' + 11 - rest,
        _ => b'0',
    }
}
