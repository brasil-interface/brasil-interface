use super::json::parse;
use super::*;
use crate::ErrorKind;

const PAYMENT: &str = "pixPayment.R5";

fn body() -> Body {
    Body::new("pixPayment.getPayments", PAYMENT)
}

/// The object of a text that the reader takes as JSON.
fn object(text: &str) -> Object {
    body().parse(text).unwrap()
}

#[test]
fn strict_json_takes_what_rfc_8259_writes() {
    for text in [
        "{}",
        " [ ] ",
        r#"{"a":[1,-0,1.5e+3,1E-2,true,false,null]}"#,
        r#""\u0041""#,
        "\"\u{7f}\"",
        r#"["\"\\\/\b\f\n\r\t"]"#,
    ] {
        assert!(parse(text).is_some(), "{text}");
    }
}

#[test]
fn escapes_decode_to_their_characters() {
    let node = object(r#"{"a":"\"\\\/\b\f\n\r\t\u0041\u0000","b":"\ud83d\ude00"}"#);
    assert_eq!(
        node.get("a"),
        Some(&Value::Text("\"\\/\u{8}\u{c}\n\r\tA\0".to_owned()))
    );
    assert_eq!(node.get("b"), Some(&Value::Text("😀".to_owned())));
}

#[test]
fn bad_escapes_and_lone_surrogates_are_refused() {
    for text in [
        r#""\x""#,
        r#""\u12""#,
        r#""\uZZZZ""#,
        r#""\uD800""#,
        r#""\uD800\u0041""#,
        r#""\uDC00""#,
        r#""\"#,
        r#""\é""#,
    ] {
        assert!(parse(text).is_none(), "{text}");
    }
}

#[test]
fn a_control_character_in_a_string_is_refused() {
    for text in ["\"a\u{1}b\"", "\"a\nb\"", "\"a\tb\""] {
        assert!(parse(text).is_none(), "{text:?}");
    }
}

#[test]
fn numbers_follow_the_grammar_of_json() {
    for text in [
        "01", "1.", "-", "1e", "1e+", ".5", "+1", "-01", "1.e3", "0x1",
    ] {
        assert!(parse(text).is_none(), "{text}");
    }
    for text in ["0", "-0", "10.5", "1E+3", "1e-3"] {
        assert!(parse(text).is_some(), "{text}");
    }
}

#[test]
fn nesting_is_refused_past_64_levels() {
    let lists = |n: usize| format!("{}{}", "[".repeat(n), "]".repeat(n));
    assert!(parse(&lists(64)).is_some());
    assert!(parse(&lists(65)).is_none());
    let objects = |n: usize| format!("{}1{}", r#"{"a":"#.repeat(n), "}".repeat(n));
    assert!(parse(&objects(64)).is_some());
    assert!(parse(&objects(65)).is_none());
}

#[test]
fn text_after_the_value_and_broken_structure_are_refused() {
    for text in [
        "{} x",
        "{}{}",
        r#"{"a":1,}"#,
        "[1,]",
        r#"{"a" 1}"#,
        r#"{"a":1 "b":2}"#,
        "[1 2]",
        "{\"a\":}",
        "'a'",
        "/*c*/{}",
        "[",
        r#"{"a":1"#,
        "",
        "tru",
        "truex",
        "nul",
    ] {
        assert!(parse(text).is_none(), "{text}");
    }
}

#[test]
fn a_body_has_up_to_1_000_000_code_points() {
    let start = r#"{"pix":[],"x":""#;
    let text = format!(r#"{start}{}"}}"#, "😀".repeat(1_000_000 - start.len() - 2));
    assert!(body().parse(&text).is_ok());
    let longer = format!("{text} ");
    assert_eq!(body().parse(&longer).unwrap_err().rule, PAYMENT);
}

#[test]
fn a_repeated_key_keeps_its_last_value() {
    let node = object(r#"{"a":"1","a":"2"}"#);
    assert_eq!(node.get("a"), Some(&Value::Text("2".to_owned())));
}

#[test]
fn a_body_is_a_json_object_or_it_is_refused() {
    assert!(body().parse(" {\"a\":1} ").is_ok());
    for text in ["[]", "1", "\"x\"", "{", ""] {
        let error = body().parse(text).unwrap_err();
        assert_eq!(
            (error.kind, error.rule),
            (ErrorKind::InvalidInput, PAYMENT),
            "{text}"
        );
    }
}

#[test]
fn an_absent_or_null_object_is_empty_and_a_required_one_is_not() {
    let read = body();
    let node = object(r#"{"n":null,"t":"x"}"#);
    assert!(read.child(&node, "absent").unwrap().get("n").is_none());
    assert!(read.child(&node, "n").unwrap().get("n").is_none());
    assert!(read.child(&node, "t").is_err());
    assert!(read.object(&node, "absent").is_err());
    assert!(read.object(&node, "n").is_err());
}

#[test]
fn a_list_is_absent_or_a_list_of_objects() {
    let read = body();
    let node = object(r#"{"n":null,"l":[{}],"t":"x","bad":[1]}"#);
    assert!(
        read.list(&node, "absent", "pixPayment.R6")
            .unwrap()
            .is_none()
    );
    assert!(read.list(&node, "n", "pixPayment.R6").unwrap().is_none());
    let items = read.list(&node, "l", "pixPayment.R6").unwrap();
    assert_eq!(items.map(|items| items.len()), Some(1));
    let wrong = read.list(&node, "t", "pixPayment.R6").unwrap_err();
    assert_eq!(wrong.rule, "pixPayment.R6");
    let item = read.list(&node, "bad", "pixPayment.R6").unwrap_err();
    assert_eq!(item.rule, PAYMENT);
    let missing = read
        .required_list(&node, "absent", "pixPayment.R6")
        .unwrap_err();
    assert_eq!(missing.rule, "pixPayment.R6");
}

#[test]
fn text_is_absent_or_text_that_is_not_empty() {
    let read = body();
    let node = object(r#"{"n":null,"e":"","s":"x","num":1}"#);
    assert_eq!(read.optional(&node, "absent").unwrap(), None);
    assert_eq!(read.optional(&node, "n").unwrap(), None);
    assert_eq!(read.optional(&node, "s").unwrap(), Some("x"));
    assert!(read.optional(&node, "e").is_err());
    assert!(read.optional(&node, "num").is_err());
    assert!(read.text(&node, "absent").is_err());
    assert_eq!(read.text(&node, "s").unwrap(), "x");
}

#[test]
fn an_amount_is_one_to_ten_digits_a_point_and_two_places() {
    let read = body();
    let with = |text: &str| Object(vec![("v".to_owned(), Value::Text(text.to_owned()))]);
    for good in ["0.00", "7.89", "0123.45", "1234567890.12"] {
        assert_eq!(read.amount(&with(good), "v").unwrap(), good);
    }
    for bad in [
        ".50",
        "1.5",
        "1.500",
        "12345678901.00",
        "1,00",
        "1.",
        "a.00",
    ] {
        assert!(read.amount(&with(bad), "v").is_err(), "{bad}");
    }
    let empty = Object(Vec::new());
    assert!(read.amount(&empty, "v").is_err());
    assert_eq!(read.optional_amount(&empty, "v").unwrap(), None);
    let number = Object(vec![("v".to_owned(), Value::Other)]);
    assert!(read.optional_amount(&number, "v").is_err());
}

#[test]
fn the_reader_refuses_each_way_a_string_or_a_number_can_break() {
    for text in [
        r#""abc"#,
        r#"{"a"#,
        r#"{"\x":1}"#,
        r#""\uD800\uZZZZ""#,
        r#""\uD800\u12""#,
        "-a",
    ] {
        assert!(parse(text).is_none(), "{text}");
    }
}
