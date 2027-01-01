//! Minimum price of a full-load truck trip, by the ANTT tables (`freight.R1`-`freight.R7`).
//!
//! ```
//! use brasil_interface::freight::{self, FreightInput};
//! let result = freight::calculate(&FreightInput {
//!     date: "2026-10-15".to_owned(),
//!     table: "A".to_owned(),
//!     cargo: "granel_solido".to_owned(),
//!     axles: 7,
//!     distance_km: "300".to_owned(),
//!     empty_return_km: None,
//! })
//! .unwrap();
//! assert_eq!(result.floor, "3289.82");
//! ```

use crate::Error;
use crate::calendar;
use crate::error::{invalid_argument, invalid_input, out_of_range};
use crate::generated_freight_freight::{FREIGHT_FREIGHT, FreightFreightRow};
use crate::norm::all_digits;

const FN: &str = "freight.calculate";
/// One cent, in the unit of the exact sum: 0.001 km x R$ 0.0001 x 0.01.
const CENT: u64 = 10_000_000;

/// A trip for [`calculate`].
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FreightInput {
    /// The day of the trip, `YYYY-MM-DD` (`freight.R1`).
    pub date: String,
    /// The ANTT table: `A`, `B`, `C` or `D` (`freight.R5`).
    pub table: String,
    /// The cargo type, like `granel_solido` (`freight.R5`).
    pub cargo: String,
    /// Every axle of the vehicle combination, 2 or more (`freight.R4`).
    pub axles: i64,
    /// The loaded distance, like `"300"` or `"123.4"` (`freight.R2`).
    pub distance_km: String,
    /// The distance of the empty return, when its payment is due (`freight.R2`).
    pub empty_return_km: Option<String>,
}

/// What [`calculate`] returns.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FreightResult {
    /// The minimum freight floor in reais: `"3289.82"`.
    pub floor: String,
    /// The distance coefficient, in reais per kilometre.
    pub ccd: &'static str,
    /// The loading and unloading coefficient, in reais.
    pub cc: &'static str,
    /// The axle column used, which can differ from the count asked (`freight.R4`).
    pub axles: i64,
    /// The official act of the table.
    pub act: &'static str,
    /// The first day of the table.
    pub valid_from: &'static str,
    /// The last day of the table.
    pub valid_until: &'static str,
}

/// A distance in metres, or `None` when `text` is not one (`freight.R2`).
fn metres_of(text: &str) -> Option<u64> {
    let (whole, places) = text.split_once('.').unwrap_or((text, "0"));
    let shaped = (1..=6).contains(&whole.len()) && (1..=3).contains(&places.len());
    if !(shaped && all_digits(whole) && all_digits(places)) {
        return None;
    }
    format!("{whole}{places:0<3}").parse().ok()
}

/// A coefficient of the table without its point: `"8.2316"` is 82316.
fn units(coefficient: &str) -> u64 {
    coefficient.replace('.', "").parse().unwrap_or_default()
}

/// The coefficients in force on the day for the vehicle and the cargo (`freight.R3`-`freight.R5`).
fn row_for(fields: &FreightInput) -> Result<&'static FreightFreightRow, Error> {
    let bad = |field, rule, message| Err(invalid_argument(FN, field, rule, message));
    let date = fields.date.as_str();
    let mut rows: Vec<_> = FREIGHT_FREIGHT
        .iter()
        .filter(|row| (row.0..=row.1).contains(&date))
        .collect();
    if rows.is_empty() {
        let message = "no official table for this date in this version";
        return Err(out_of_range(FN, "freight.R3", message));
    }
    if fields.axles < 2 {
        return bad("axles", "freight.R4", "axles must be 2 or more");
    }
    rows.retain(|row| row.3 == fields.table);
    if rows.is_empty() {
        return bad("table", "freight.R5", "table must be A, B, C or D");
    }
    rows.retain(|row| row.4 == fields.cargo);
    // From fewer to more axles: the last column up to the count asked, or else the first one (R4).
    let up_to =
        |row: &&&'static FreightFreightRow| row.5.parse().is_ok_and(|n: i64| n <= fields.axles);
    rows.iter()
        .rev()
        .find(up_to)
        .or_else(|| rows.first())
        .copied()
        .ok_or_else(|| invalid_argument(FN, "cargo", "freight.R5", "unknown cargo type"))
}

/// The minimum price of a full-load truck trip, by the ANTT table in force on the day (`freight.R3`,
/// `freight.R6`). The toll is not part of it and is paid on top.
///
/// # Errors
///
/// [`ErrorKind::InvalidInput`](crate::ErrorKind::InvalidInput) for a bad `date` (`freight.R1`),
/// [`ErrorKind::OutOfRange`](crate::ErrorKind::OutOfRange) for a day with no official table in this
/// version (`freight.R3`), and [`ErrorKind::InvalidArgument`](crate::ErrorKind::InvalidArgument) for
/// any other bad field (`freight.R2`, `freight.R4`,
/// `freight.R5`).
pub fn calculate(fields: &FreightInput) -> Result<FreightResult, Error> {
    if calendar::parse(&fields.date).is_none() {
        return Err(invalid_input(FN, "freight.R1"));
    }
    let bad = |field, message| invalid_argument(FN, field, "freight.R2", message);
    let loaded = metres_of(&fields.distance_km)
        .filter(|metres| *metres > 0)
        .ok_or_else(|| bad("distanceKm", "distanceKm must be above zero, like 123.4"))?;
    let empty = metres_of(fields.empty_return_km.as_deref().unwrap_or("0"))
        .ok_or_else(|| bad("emptyReturnKm", "emptyReturnKm must be like 123.4"))?;
    let &(valid_from, valid_until, act, _, _, column, ccd, cc) = row_for(fields)?;
    // Distances are below 10^9 metres and coefficients below 10^7 units, so the sum fits in 64 bits.
    let sum = (loaded * 100 + empty * 92) * units(ccd) + units(cc) * CENT;
    let cents = (sum + CENT / 2) / CENT;
    Ok(FreightResult {
        floor: format!("{}.{:02}", cents / 100, cents % 100),
        ccd,
        cc,
        axles: column.parse().unwrap_or_default(),
        act,
        valid_from,
        valid_until,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn trip() -> FreightInput {
        FreightInput {
            date: "2026-10-15".to_owned(),
            table: "A".to_owned(),
            cargo: "granel_solido".to_owned(),
            axles: 7,
            distance_km: "300".to_owned(),
            empty_return_km: None,
        }
    }

    /// The result of [`trip`] after `change`.
    fn with(change: impl FnOnce(&mut FreightInput)) -> Result<FreightResult, Error> {
        let mut fields = trip();
        change(&mut fields);
        calculate(&fields)
    }

    #[test]
    fn gives_the_floor_and_the_coefficients_used() {
        assert_eq!(
            calculate(&trip()),
            Ok(FreightResult {
                floor: "3289.82".to_owned(),
                ccd: "8.2316",
                cc: "820.34",
                axles: 7,
                act: "Portaria SUROC nº 22/2026",
                valid_from: "2026-09-30",
                valid_until: "2027-01-06",
            })
        );
    }

    #[test]
    fn adds_92_percent_of_the_distance_cost_of_an_empty_return() {
        let result = with(|t| t.empty_return_km = Some("300".to_owned())).unwrap();
        assert_eq!(result.floor, "5561.74");
    }

    #[test]
    fn rounds_a_tie_up() {
        let result = with(|t| {
            t.axles = 3;
            t.distance_km = "30".to_owned();
        });
        assert_eq!(result.unwrap().floor, "709.91");
    }

    #[test]
    fn takes_the_longest_distances() {
        let result = with(|t| {
            t.distance_km = "999999.999".to_owned();
            t.empty_return_km = Some("999999.999".to_owned());
        });
        // 999999.999 x 1.92 x 8.2316 + 820.34 = 15805492.3241...
        assert_eq!(result.unwrap().floor, "15805492.32");
    }

    #[test]
    fn uses_the_nearest_axle_column() {
        for (axles, column) in [(2, 2), (7, 7), (8, 7), (9, 9), (10, 9), (i64::MAX, 9)] {
            assert_eq!(with(|t| t.axles = axles).unwrap().axles, column);
        }
        let blank = with(|t| {
            t.table = "B".to_owned();
            t.axles = 3;
        });
        assert_eq!(blank.unwrap().axles, 4);
        let blank = with(|t| t.cargo = "carga_granel_pressurizada".to_owned());
        assert_eq!(blank.unwrap().axles, 6);
    }

    #[test]
    fn the_first_and_last_days_of_the_table_are_in_force() {
        for date in ["2026-09-30", "2027-01-06"] {
            assert!(with(|t| t.date = date.to_owned()).is_ok());
        }
    }

    #[test]
    fn reads_a_distance_in_metres() {
        for (text, metres) in [
            ("0", Some(0)),
            ("123.4", Some(123_400)),
            ("000001.005", Some(1_005)),
            ("", None),
            (".5", None),
            ("1.", None),
            ("1.2345", None),
            ("1234567", None),
            ("-1", None),
            ("1.a", None),
            ("1.2.3", None),
            (" 1", None),
        ] {
            assert_eq!(metres_of(text), metres, "{text}");
        }
    }

    #[test]
    fn refuses_a_bad_field() {
        type Change = fn(&mut FreightInput);
        let cases: [(Change, &str, &str, Option<&str>); 8] = [
            (
                |t| t.date = "2026-02-30".to_owned(),
                "invalid_input",
                "freight.R1",
                None,
            ),
            (
                |t| t.distance_km = "0".to_owned(),
                "invalid_argument",
                "freight.R2",
                Some("distanceKm"),
            ),
            (
                |t| t.empty_return_km = Some("-1".to_owned()),
                "invalid_argument",
                "freight.R2",
                Some("emptyReturnKm"),
            ),
            (
                |t| t.date = "2026-09-29".to_owned(),
                "out_of_range",
                "freight.R3",
                None,
            ),
            (
                |t| t.date = "2027-07-21".to_owned(),
                "out_of_range",
                "freight.R3",
                None,
            ),
            (
                |t| t.axles = 1,
                "invalid_argument",
                "freight.R4",
                Some("axles"),
            ),
            (
                |t| t.table = "E".to_owned(),
                "invalid_argument",
                "freight.R5",
                Some("table"),
            ),
            (
                |t| t.cargo = "madeira".to_owned(),
                "invalid_argument",
                "freight.R5",
                Some("cargo"),
            ),
        ];
        for (change, kind, rule, field) in cases {
            let error = with(change).unwrap_err();
            assert_eq!(
                (error.kind.as_str(), error.rule, error.field),
                (kind, rule, field)
            );
            assert_eq!(error.function, "freight.calculate");
        }
    }
}
