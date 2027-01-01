//! What a .pfx asks for, read before any key is derived from its password (cmsSign.R2).
//! `bcder` reads it, because some programs write a .pfx in BER, which the `der` crate refuses.

use std::convert::Infallible;

use bcder::decode::{Constructed, DecodeError, IntoSource, Source};
use bcder::{Mode, OctetString, Oid, Tag};

const MAX_KDF_ITERATIONS: u32 = 600_000;
const MAX_TOTAL_KDF_ITERATIONS: u32 = 2_000_000;

const DATA: &str = "1.2.840.113549.1.7.1";
const ENCRYPTED_DATA: &str = "1.2.840.113549.1.7.6";
const PBES2: &str = "1.2.840.113549.1.5.13";
const PBKDF2: &str = "1.2.840.113549.1.5.12";
const PBMAC1: &str = "1.2.840.113549.1.5.14";
const KEY_BAG: &str = "1.2.840.113549.1.12.10.1.1";
const SHROUDED_KEY_BAG: &str = "1.2.840.113549.1.12.10.1.2";
const SAFE_CONTENTS: &str = "1.2.840.113549.1.12.10.1.6";

type Read<T> = Result<T, DecodeError<Infallible>>;

#[derive(Default)]
struct Asks {
    counts: Vec<u32>,
    keys: usize,
}

/// Whether the counts are within the caps and no second private key is in sight.
/// `None` when the file is malformed or has data after it, has no MAC, or has a MAC with a count of its own (PBMAC1).
pub(crate) fn within(pfx: &[u8]) -> Option<bool> {
    let mut asks = Asks::default();
    let mut source = pfx.into_source();
    let safe = Mode::Ber
        .decode(&mut source, |cons| {
            cons.take_sequence(|cons| {
                cons.take_u8()?;
                let safe = cons.take_sequence(|cons| {
                    expect_oid(cons, DATA)?;
                    octets(cons)
                })?;
                asks.counts.push(mac_count(cons)?);
                Ok(safe)
            })
        })
        .ok()?;
    if source.request(1).ok()? > 0 {
        return None; // data after the file
    }
    read_safe(&safe, &mut asks).ok()?;
    let total = asks
        .counts
        .iter()
        .try_fold(0_u32, |sum, n| sum.checked_add(*n));
    Some(
        asks.keys <= 1
            && asks
                .counts
                .iter()
                .all(|n| (1..=MAX_KDF_ITERATIONS).contains(n))
            && total.is_some_and(|total| total <= MAX_TOTAL_KDF_ITERATIONS),
    )
}

/// Skips what is left of a value. `skip_all` of `bcder` 0.7 fails in one of indefinite length.
fn skip_rest<S: Source<Error = Infallible>>(cons: &mut Constructed<'_, S>) -> Read<()> {
    while cons.skip_opt(|_, _, _| Ok(()))?.is_some() {}
    Ok(())
}

fn mac_count<S: Source<Error = Infallible>>(cons: &mut Constructed<'_, S>) -> Read<u32> {
    cons.take_sequence(|cons| {
        cons.take_sequence(|cons| {
            cons.take_sequence(|cons| {
                if oid(cons)? == PBMAC1 {
                    return Err(cons.content_err("PBMAC1"));
                }
                skip_rest(cons)
            })?;
            skip_rest(cons)
        })?;
        cons.skip_one()?;
        Ok(cons.take_opt_u32()?.unwrap_or(1))
    })
}

/// Reads the `AuthenticatedSafe`, a list of `ContentInfo`.
fn read_safe(safe: &[u8], asks: &mut Asks) -> Read<()> {
    Mode::Ber.decode(safe, |cons| {
        cons.take_sequence(|cons| {
            while let Some(()) = cons.take_opt_sequence(|cons| {
                if oid(cons)? == ENCRYPTED_DATA {
                    let count = cons.take_constructed_if(Tag::CTX_0, encrypted_count)?;
                    asks.counts.push(count);
                    return Ok(());
                }
                read_bags(&octets(cons)?, asks)
            })? {}
            Ok(())
        })
    })
}

fn encrypted_count<S: Source<Error = Infallible>>(cons: &mut Constructed<'_, S>) -> Read<u32> {
    cons.take_sequence(|cons| {
        cons.take_u8()?;
        let count = cons.take_sequence(|cons| {
            oid(cons)?;
            let count = iterations(cons)?;
            skip_rest(cons)?;
            Ok(count)
        })?;
        skip_rest(cons)?;
        Ok(count)
    })
}

/// Reads the `SafeContents` of a part that is not encrypted.
fn read_bags(contents: &[u8], asks: &mut Asks) -> Read<()> {
    Mode::Ber.decode(contents, |cons| {
        cons.take_sequence(|cons| {
            while let Some(()) = cons.take_opt_sequence(|cons| {
                let id = oid(cons)?;
                if id == SAFE_CONTENTS {
                    return Err(cons.content_err("nested safe contents"));
                }
                asks.keys += usize::from(id == SHROUDED_KEY_BAG || id == KEY_BAG);
                if id == SHROUDED_KEY_BAG {
                    let count = cons.take_constructed_if(Tag::CTX_0, |cons| {
                        cons.take_sequence(|cons| {
                            let count = iterations(cons)?;
                            skip_rest(cons)?;
                            Ok(count)
                        })
                    })?;
                    asks.counts.push(count);
                }
                skip_rest(cons)
            })? {}
            Ok(())
        })
    })
}

/// The iteration count of an encryption algorithm.
fn iterations<S: Source<Error = Infallible>>(cons: &mut Constructed<'_, S>) -> Read<u32> {
    cons.take_sequence(|cons| {
        if oid(cons)? != PBES2 {
            return salt_and_count(cons);
        }
        cons.take_sequence(|cons| {
            let count = cons.take_sequence(|cons| {
                expect_oid(cons, PBKDF2)?;
                salt_and_count(cons)
            })?;
            skip_rest(cons)?;
            Ok(count)
        })
    })
}

fn salt_and_count<S: Source<Error = Infallible>>(cons: &mut Constructed<'_, S>) -> Read<u32> {
    cons.take_sequence(|cons| {
        cons.skip_one()?;
        let count = cons.take_u32()?;
        skip_rest(cons)?;
        Ok(count)
    })
}

/// The OCTET STRING inside an explicit tag 0, in one part or in several.
fn octets<S: Source<Error = Infallible>>(cons: &mut Constructed<'_, S>) -> Read<Vec<u8>> {
    let text = cons.take_constructed_if(Tag::CTX_0, OctetString::take_from)?;
    Ok(text.to_bytes().to_vec())
}

fn oid<S: Source<Error = Infallible>>(cons: &mut Constructed<'_, S>) -> Read<String> {
    Ok(Oid::take_from(cons)?.to_string())
}

fn expect_oid<S: Source<Error = Infallible>>(
    cons: &mut Constructed<'_, S>,
    want: &str,
) -> Read<()> {
    if oid(cons)? == want {
        Ok(())
    } else {
        Err(cons.content_err("another content type"))
    }
}
