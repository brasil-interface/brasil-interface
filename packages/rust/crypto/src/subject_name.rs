//! Formats a certificate subject as cmsSign.R5 says.

use std::fmt::Write;

use x509_cert::attr::AttributeTypeAndValue;
use x509_cert::der::{Decode, Encode, Tag, Tagged};
use x509_cert::name::Name;

/// Formats a DER subject.
pub(crate) fn format(der: &[u8]) -> Result<String, x509_cert::der::Error> {
    let name = Name::from_der(der)?;
    let mut parts = Vec::new();
    for rdn in name.0.iter().rev() {
        let attributes = rdn
            .0
            .iter()
            .map(format_attribute)
            .collect::<Result<Vec<_>, _>>()?;
        parts.push(attributes.join("+"));
    }
    Ok(parts.join(","))
}

/// The RFC 4514 section 3 table. Any other attribute is written as its dotted OID.
fn short_name(oid: &str) -> Option<&'static str> {
    Some(match oid {
        "2.5.4.3" => "CN",
        "2.5.4.6" => "C",
        "2.5.4.7" => "L",
        "2.5.4.8" => "ST",
        "2.5.4.9" => "STREET",
        "2.5.4.10" => "O",
        "2.5.4.11" => "OU",
        "0.9.2342.19200300.100.1.1" => "UID",
        "0.9.2342.19200300.100.1.25" => "DC",
        _ => return None,
    })
}

fn format_attribute(attr: &AttributeTypeAndValue) -> Result<String, x509_cert::der::Error> {
    let oid = attr.oid.to_string();
    let name = short_name(&oid);
    let is_text = match attr.value.tag() {
        Tag::Utf8String => true,
        Tag::PrintableString | Tag::Ia5String => attr.value.value().is_ascii(),
        _ => false,
    };
    if let (Some(name), true, Ok(text)) = (name, is_text, std::str::from_utf8(attr.value.value())) {
        return Ok(format!("{name}={}", escape(text)));
    }
    let mut out = format!("{}=#", name.unwrap_or(&oid));
    for byte in attr.value.to_der()? {
        let _ = write!(out, "{byte:02x}");
    }
    Ok(out)
}

/// RFC 4514 section 2.4.
fn escape(value: &str) -> String {
    let mut out = String::with_capacity(value.len());
    for (idx, ch) in value.char_indices() {
        if ch == '\0' {
            out.push_str("\\00");
            continue;
        }
        if matches!(ch, '\\' | ',' | '+' | '"' | '<' | '>' | ';')
            || (idx == 0 && matches!(ch, ' ' | '#'))
            || (idx + 1 == value.len() && ch == ' ')
        {
            out.push('\\');
        }
        out.push(ch);
    }
    out
}
