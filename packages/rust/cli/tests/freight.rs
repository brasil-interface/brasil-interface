//! CLI dispatch tests for `freight.calculate` record fields.

use brasili::call::{self, Failure, Request};
use serde_json::{Map, Value, json};

fn calculate(fields: Value) -> Result<Value, Failure> {
    call::run(&Request {
        id: "freight.calculate",
        args: &[fields],
        options: &Map::new(),
    })
}

#[test]
fn freight_calculate_answers_with_the_spec_names() {
    let trip = json!({
        "date": "2026-10-15", "table": "A", "cargo": "granel_solido", "axles": 8,
        "distanceKm": "300", "emptyReturnKm": null,
    });
    let expected = json!({
        "floor": "3289.82", "ccd": "8.2316", "cc": "820.34", "axles": 7,
        "act": "Portaria SUROC nº 22/2026", "validFrom": "2026-09-30", "validUntil": "2027-01-20",
    });
    assert!(matches!(calculate(trip), Ok(result) if result == expected));
}

#[test]
fn freight_calculate_rejects_bad_record_fields() {
    let cases = [
        json!("not-an-object"),
        json!({"extra": 1}),
        json!({}),
        json!({"date": "2026-10-15"}),
        json!({"date": "2026-10-15", "table": "A"}),
        json!({"date": "2026-10-15", "table": "A", "cargo": "granel_solido"}),
        json!({"date": "2026-10-15", "table": "A", "cargo": "granel_solido", "axles": 2.5}),
        json!({"date": "2026-10-15", "table": "A", "cargo": "granel_solido", "axles": 7}),
        json!({
            "date": "2026-10-15", "table": "A", "cargo": "granel_solido", "axles": 7,
            "distanceKm": "300", "emptyReturnKm": 300,
        }),
    ];
    for fields in cases {
        assert!(matches!(calculate(fields), Err(Failure::Request { .. })));
    }
}
