//! What a .pfx asks for, read before any key is derived from its password (cmsSign.R2).

use x509_cert::der::asn1::{AnyRef, ObjectIdentifier, OctetStringRef};
use x509_cert::der::{Decode, Reader, SliceReader, Tag, Tagged};

const MAX_KDF_ITERATIONS: u32 = 300_000;
const MAX_TOTAL_KDF_ITERATIONS: u32 = 1_000_000;

const fn oid(text: &str) -> ObjectIdentifier {
    ObjectIdentifier::new_unwrap(text)
}
const DATA: ObjectIdentifier = oid("1.2.840.113549.1.7.1");
const ENCRYPTED_DATA: ObjectIdentifier = oid("1.2.840.113549.1.7.6");
const PBES2: ObjectIdentifier = oid("1.2.840.113549.1.5.13");
const PBKDF2: ObjectIdentifier = oid("1.2.840.113549.1.5.12");
const KEY_BAG: ObjectIdentifier = oid("1.2.840.113549.1.12.10.1.1");
const SHROUDED_KEY_BAG: ObjectIdentifier = oid("1.2.840.113549.1.12.10.1.2");
const SAFE_CONTENTS: ObjectIdentifier = oid("1.2.840.113549.1.12.10.1.6");

/// Whether the counts are within the caps and no second private key is in sight.
/// `None` when the file is malformed.
pub(crate) fn within(pfx: &[u8]) -> Option<bool> {
    let file = children(AnyRef::from_der(pfx).ok()?)?;
    let mut counts = vec![match file.get(2) {
        Some(mac) => match children(*mac)?.get(2) {
            Some(n) => n.decode_as::<u32>().ok()?,
            None => 1,
        },
        None => 1,
    }];
    let mut keys = 0;
    for info in data_of(*file.get(1)?)? {
        let parts = children(info)?;
        if first_oid(&parts)? == ENCRYPTED_DATA {
            let encrypted = at(at(*parts.get(1)?, 0)?, 1)?;
            counts.push(iterations(at(encrypted, 1)?)?);
            continue;
        }
        for bag in data_of(info)? {
            let parts = children(bag)?;
            let id = first_oid(&parts)?;
            if id == SAFE_CONTENTS {
                return None;
            }
            if id == SHROUDED_KEY_BAG {
                counts.push(iterations(at(at(*parts.get(1)?, 0)?, 0)?)?);
            }
            keys += usize::from(id == SHROUDED_KEY_BAG || id == KEY_BAG);
        }
    }
    let total = counts.iter().try_fold(0_u32, |sum, n| sum.checked_add(*n));
    Some(
        keys <= 1
            && counts.iter().all(|n| (1..=MAX_KDF_ITERATIONS).contains(n))
            && total.is_some_and(|total| total <= MAX_TOTAL_KDF_ITERATIONS),
    )
}

fn iterations(algorithm: AnyRef<'_>) -> Option<u32> {
    let mut parts = children(algorithm)?;
    if first_oid(&parts)? == PBES2 {
        parts = children(at(*parts.get(1)?, 0)?)?;
        if first_oid(&parts)? != PBKDF2 {
            return None;
        }
    }
    at(*parts.get(1)?, 1)?.decode_as().ok()
}

/// The values inside the OCTET STRING of a `ContentInfo` of type data.
fn data_of(info: AnyRef<'_>) -> Option<Vec<AnyRef<'_>>> {
    let parts = children(info)?;
    if first_oid(&parts)? != DATA {
        return None;
    }
    let data: OctetStringRef<'_> = at(*parts.get(1)?, 0)?.decode_as().ok()?;
    children(AnyRef::from_der(data.as_bytes()).ok()?)
}

fn first_oid(parts: &[AnyRef<'_>]) -> Option<ObjectIdentifier> {
    parts.first()?.decode_as().ok()
}

fn at(value: AnyRef<'_>, index: usize) -> Option<AnyRef<'_>> {
    children(value)?.get(index).copied()
}

/// The values of a SEQUENCE or of an explicit tag.
fn children(value: AnyRef<'_>) -> Option<Vec<AnyRef<'_>>> {
    let constructed = matches!(
        value.tag(),
        Tag::Sequence
            | Tag::ContextSpecific {
                constructed: true,
                ..
            }
    );
    let mut reader = SliceReader::new(value.value()).ok()?;
    let mut parts = Vec::new();
    while constructed && !reader.is_finished() {
        parts.push(AnyRef::decode(&mut reader).ok()?);
    }
    Some(parts)
}
