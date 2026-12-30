//! The time of the simulator, from the clock of this computer.

use std::time::{SystemTime, UNIX_EPOCH};

const DAY: u64 = 86_400;
/// 1970-01-01, in days from 0000-03-01.
const EPOCH: u64 = 719_468;

/// Now, as the Pix API writes it: `2026-01-31T12:00:00.000Z`.
pub fn now() -> String {
    let passed = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default();
    stamp(EPOCH * DAY + passed.as_secs(), passed.subsec_millis())
}

/// Today in Brasília, three hours behind UTC.
pub fn today() -> String {
    let passed = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default();
    date(EPOCH + passed.as_secs().saturating_sub(3 * 3_600) / DAY)
}

/// The second of a time of RFC 3339 with `T` and `Z` or an offset, or `None` when it is not one. The
/// fraction is cut.
pub fn instant(text: &str) -> Option<u64> {
    let (local, rest) = text.split_at_checked(19)?;
    let number = |from: usize, to: usize| local.get(from..to)?.parse::<u64>().ok();
    // Years start in March, as in `date`.
    let (year, month) = match (number(0, 4)?, number(5, 7)?) {
        (year, month @ 3..) => (year, month - 3),
        (year, month) => (year.checked_sub(1)?, month + 9),
    };
    let day = 365 * year + year / 4 - year / 100 + year / 400 + (153 * month + 2) / 5;
    let clock = number(11, 13)? * 3_600 + number(14, 16)? * 60 + number(17, 19)?;
    let seconds = (day + number(8, 10)?).checked_sub(1)? * DAY + clock;
    // A day or an hour that does not exist is written back as another.
    if !stamp(seconds, 0).starts_with(local) {
        return None;
    }
    let zone = match rest.strip_prefix('.') {
        Some(fraction) => fraction
            .strip_prefix(|c: char| c.is_ascii_digit())?
            .trim_start_matches(|c: char| c.is_ascii_digit()),
        None => rest,
    };
    if zone == "Z" {
        return Some(seconds);
    }
    // `±HH:MM`, so the call below reads a time that ends in `Z` and goes no deeper.
    if zone.len() != 6 {
        return None;
    }
    let shift = instant(&format!("1970-01-01T{}:00Z", zone.get(1..)?))? - EPOCH * DAY;
    match zone.get(..1) {
        Some("+") => seconds.checked_sub(shift),
        Some("-") => Some(seconds + shift),
        _ => None,
    }
}

/// The time of a second counted from 0000-03-01.
fn stamp(seconds: u64, millis: u32) -> String {
    let (hour, minute, second) = (seconds / 3_600 % 24, seconds / 60 % 60, seconds % 60);
    let day = date(seconds / DAY);
    format!("{day}T{hour:02}:{minute:02}:{second:02}.{millis:03}Z")
}

/// The date of a day counted from 0000-03-01, in years that start in March, so the leap day is last.
fn date(day: u64) -> String {
    let (era, day) = (day / 146_097, day % 146_097);
    let year = (day - day / 1_460 + day / 36_524 - day / 146_096) / 365;
    let day = day - (365 * year + year / 4 - year / 100);
    let month = (5 * day + 2) / 153;
    let day = day - (153 * month + 2) / 5 + 1;
    let (month, next) = if month < 10 {
        (month + 3, 0)
    } else {
        (month - 9, 1)
    };
    format!("{:04}-{month:02}-{day:02}", era * 400 + year + next)
}

#[cfg(test)]
mod tests {
    use super::{DAY, EPOCH, instant, now, stamp, today};

    #[test]
    fn days_become_dates_across_leap_years() {
        let written = [
            (0, "1970-01-01T00:00:00.007Z"),
            (951_782_399, "2000-02-28T23:59:59.007Z"),
            (951_782_400, "2000-02-29T00:00:00.007Z"),
            (951_868_800, "2000-03-01T00:00:00.007Z"),
            (4_107_542_400, "2100-03-01T00:00:00.007Z"),
            (1_798_761_599, "2026-12-31T23:59:59.007Z"),
        ];
        for (seconds, text) in written {
            let seconds = EPOCH * DAY + seconds;
            assert_eq!(stamp(seconds, 7), text);
            assert_eq!(instant(text), Some(seconds));
        }
        assert!(now().get(..10) >= Some(today().as_str()));
    }

    #[test]
    fn a_time_with_an_offset_is_the_same_instant() {
        let noon = instant("2026-01-01T12:00:00Z");
        for same in [
            "2026-01-01T09:00:00-03:00",
            "2026-01-01T17:30:00.123+05:30",
            "2026-01-01T12:00:00.9Z",
        ] {
            assert_eq!(instant(same), noon, "{same}");
        }
        assert!(instant("0000-03-01T00:00:00Z") < noon);
    }

    #[test]
    fn a_time_that_is_not_one_is_none() {
        for text in [
            "",
            "2026-01-01",
            "202é01-01T12:00:00Z",
            "x026-01-01T12:00:00Z",
            "2026-x1-01T12:00:00Z",
            "2026-01-x1T12:00:00Z",
            "2026-01-01Tx2:00:00Z",
            "2026-01-01T12:x0:00Z",
            "2026-01-01T12:00:x0Z",
            "0000-01-01T12:00:00Z",
            "0000-03-00T12:00:00Z",
            "2026-02-29T12:00:00Z",
            "2026-13-01T12:00:00Z",
            "2026-01-01T24:00:00Z",
            "2026-01-01 12:00:00Z",
            "2026-01-01T12:00:00",
            "2026-01-01T12:00:00z",
            "2026-01-01T12:00:00.Z",
            "2026-01-01T12:00:0012Z",
            "2026-01-01T12:00:00+3",
            "2026-01-01T12:00:00+0300",
            "2026-01-01T12:00:00+ab:cd",
            "2026-01-01T12:00:00é3:00",
            "2026-01-01T12:00:00*03:00",
            "2026-01-01T12:00:00Zx",
            "0000-03-01T00:00:00+01:00",
        ] {
            assert_eq!(instant(text), None, "{text}");
        }
        let long = format!("2026-01-01T12:00:00+00:00{}", ":00".repeat(100_000));
        assert_eq!(instant(&long), None);
    }
}
