//! Reads the JSON of a reply as it is written (DEC-800, DEC-801): a body that nests too deep, has a number that is
//! too long or has a lone surrogate is refused, and a list is never read as a struct by position.

use serde::de::{
    DeserializeOwned, DeserializeSeed, Deserializer, Error as _, IgnoredAny, MapAccess, SeqAccess,
    Visitor,
};
use serde::forward_to_deserialize_any;
use std::fmt;

const MAX_DEPTH: usize = 100;
const MAX_NUMBER: usize = 10_000;

/// Reads `text` into `T`.
pub fn from_str<T: DeserializeOwned>(text: &str) -> Result<T, serde_json::Error> {
    if !readable(text.as_bytes()) {
        return Err(serde_json::Error::custom(
            "over a limit, or a lone surrogate",
        ));
    }
    let mut json = serde_json::Deserializer::from_str(text);
    T::deserialize(Strict(&mut json)).and_then(|value| json.end().map(|()| value))
}

/// Reads `text` as [`from_str`] does, into a type that holds `serde_json::Value`. A number out of the range of `f64`, in
/// any field, makes `Value` refuse the whole body, so such a number is read as 0.5: still a number, and no whole one.
pub fn from_str_untyped<T: DeserializeOwned>(text: &str) -> Result<T, serde_json::Error> {
    from_str(text).or_else(|error| {
        if readable(text.as_bytes()) {
            from_str(&in_range(text))
        } else {
            Err(error)
        }
    })
}

/// `text` with 0.5 for each number out of the range of `f64`. Only a valid JSON number is replaced.
fn in_range(text: &str) -> String {
    let bytes = text.as_bytes();
    let mut out = String::with_capacity(text.len());
    let mut at = 0;
    while let Some(&byte) = bytes.get(at) {
        let start = at;
        at += 1;
        if byte == b'"' {
            at = string_end(bytes, at).map_or(bytes.len(), |end| end.min(bytes.len()));
        } else {
            let number = is_number(byte);
            while bytes
                .get(at)
                .is_some_and(|&b| b != b'"' && is_number(b) == number)
            {
                at += 1;
            }
        }
        let part = &text[start..at];
        // serde_json itself says what is out of range: it rounds the last digits in its own way.
        let over = is_number(byte)
            && serde_json::from_str::<f64>(part).is_err()
            && serde_json::from_str::<IgnoredAny>(part).is_ok();
        out.push_str(if over { "0.5" } else { part });
    }
    out
}

/// Whether a byte is one that numbers are written with.
const fn is_number(byte: u8) -> bool {
    matches!(byte, b'0'..=b'9' | b'-' | b'+' | b'.' | b'e' | b'E')
}

/// Whether a body is within the limits and has no lone surrogate.
fn readable(text: &[u8]) -> bool {
    let (mut depth, mut number, mut at) = (0_usize, 0, 0);
    while let Some(&byte) = text.get(at) {
        at += 1;
        number = if is_number(byte) { number + 1 } else { 0 };
        match byte {
            b'[' | b'{' => depth += 1,
            b']' | b'}' => depth = depth.saturating_sub(1),
            b'"' => match string_end(text, at) {
                Some(end) => at = end,
                None => return false,
            },
            _ => {}
        }
        if depth > MAX_DEPTH || number > MAX_NUMBER {
            return false;
        }
    }
    true
}

/// The index after the string whose text starts at `at`, or `None` for a lone surrogate.
fn string_end(text: &[u8], mut at: usize) -> Option<usize> {
    while let Some(&byte) = text.get(at) {
        at += match byte {
            b'"' => return Some(at + 1),
            b'\\' => match (surrogate(text, at), surrogate(text, at + 6)) {
                (Some(true), Some(false)) => 12,
                (Some(_), _) => return None,
                (None, _) => 2,
            },
            _ => 1,
        };
    }
    Some(at)
}

/// Whether the escape at `at` is a high surrogate or a low one, or `None` for any other text.
fn surrogate(text: &[u8], at: usize) -> Option<bool> {
    let Some([b'\\', b'u', b'd' | b'D', second, _, _]) = text.get(at..at + 6) else {
        return None;
    };
    match second {
        b'8' | b'9' | b'a' | b'b' | b'A' | b'B' => Some(true),
        b'c'..=b'f' | b'C'..=b'F' => Some(false),
        _ => None,
    }
}

/// A deserializer, seed, visitor or access that keeps the struct rule for every value inside it.
struct Strict<T>(T);

macro_rules! same {
    ($($method:ident)*) => {$(
        fn $method<V: Visitor<'de>>(self, visitor: V) -> Result<V::Value, D::Error> {
            self.0.$method(Strict(visitor))
        }
    )*};
}

impl<'de, D: Deserializer<'de>> Deserializer<'de> for Strict<D> {
    type Error = D::Error;

    same! {
        deserialize_any deserialize_bool deserialize_i64 deserialize_u64 deserialize_f64 deserialize_str
        deserialize_string deserialize_option deserialize_seq deserialize_map deserialize_identifier
        deserialize_ignored_any
    }

    /// A struct is read from an object only. Left alone, `serde_json` also fills it from a list.
    fn deserialize_struct<V: Visitor<'de>>(
        self,
        _name: &'static str,
        _fields: &'static [&'static str],
        visitor: V,
    ) -> Result<V::Value, D::Error> {
        self.0.deserialize_map(Strict(visitor))
    }

    /// `RawValue` asks for itself here by name, and keeps its text.
    fn deserialize_newtype_struct<V: Visitor<'de>>(
        self,
        name: &'static str,
        visitor: V,
    ) -> Result<V::Value, D::Error> {
        self.0.deserialize_newtype_struct(name, visitor)
    }

    forward_to_deserialize_any! {
        i8 i16 i32 i128 u8 u16 u32 u128 f32 char bytes byte_buf unit unit_struct tuple tuple_struct enum
    }
}

macro_rules! visit {
    ($($method:ident: $type:ty)*) => {$(
        fn $method<E: serde::de::Error>(self, v: $type) -> Result<V::Value, E> {
            self.0.$method(v)
        }
    )*};
}

impl<'de, V: Visitor<'de>> Visitor<'de> for Strict<V> {
    type Value = V::Value;

    fn expecting(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        self.0.expecting(f)
    }

    visit! { visit_bool: bool visit_i64: i64 visit_u64: u64 visit_f64: f64 visit_str: &str visit_borrowed_str: &'de str visit_string: String }

    fn visit_none<E: serde::de::Error>(self) -> Result<V::Value, E> {
        self.0.visit_none()
    }

    fn visit_unit<E: serde::de::Error>(self) -> Result<V::Value, E> {
        self.0.visit_unit()
    }

    fn visit_some<D: Deserializer<'de>>(self, value: D) -> Result<V::Value, D::Error> {
        self.0.visit_some(Strict(value))
    }

    fn visit_seq<A: SeqAccess<'de>>(self, items: A) -> Result<V::Value, A::Error> {
        self.0.visit_seq(Strict(items))
    }

    fn visit_map<A: MapAccess<'de>>(self, entries: A) -> Result<V::Value, A::Error> {
        self.0.visit_map(Strict(entries))
    }
}

impl<'de, S: DeserializeSeed<'de>> DeserializeSeed<'de> for Strict<S> {
    type Value = S::Value;

    fn deserialize<D: Deserializer<'de>>(self, value: D) -> Result<S::Value, D::Error> {
        self.0.deserialize(Strict(value))
    }
}

impl<'de, A: SeqAccess<'de>> SeqAccess<'de> for Strict<A> {
    type Error = A::Error;

    fn next_element_seed<S: DeserializeSeed<'de>>(
        &mut self,
        seed: S,
    ) -> Result<Option<S::Value>, A::Error> {
        self.0.next_element_seed(Strict(seed))
    }
}

impl<'de, A: MapAccess<'de>> MapAccess<'de> for Strict<A> {
    type Error = A::Error;

    fn next_key_seed<S: DeserializeSeed<'de>>(
        &mut self,
        seed: S,
    ) -> Result<Option<S::Value>, A::Error> {
        self.0.next_key_seed(Strict(seed))
    }

    fn next_value_seed<S: DeserializeSeed<'de>>(&mut self, seed: S) -> Result<S::Value, A::Error> {
        self.0.next_value_seed(Strict(seed))
    }
}

#[cfg(test)]
mod tests {
    use serde::Deserialize;
    use serde_json::value::RawValue;

    use super::{from_str, from_str_untyped, in_range, readable};

    #[test]
    fn a_body_has_at_most_100_levels_short_numbers_and_whole_surrogate_pairs() {
        for (body, ok) in [
            (["[".repeat(100), "]".repeat(100)].concat(), true),
            (["[".repeat(101), "]".repeat(101)].concat(), false),
            (
                ["{\"a\":".repeat(101), "1".to_owned(), "}".repeat(101)].concat(),
                false,
            ),
            (
                ["[".to_owned(), "[],".repeat(101), "1]".to_owned()].concat(),
                true,
            ),
            (
                ["[\"".to_owned(), "[".repeat(101), "\"]".to_owned()].concat(),
                true,
            ),
            (
                ["[\"\\\"".to_owned(), "[".repeat(101), "\\\\\"]".to_owned()].concat(),
                true,
            ),
            (
                ["[".to_owned(), "9".repeat(10_000), "]".to_owned()].concat(),
                true,
            ),
            (
                ["[".to_owned(), "9".repeat(10_001), "]".to_owned()].concat(),
                false,
            ),
            (["9".repeat(10_001)].concat(), false),
            (
                ["[\"".to_owned(), "9".repeat(10_001), "\"]".to_owned()].concat(),
                true,
            ),
            (
                [
                    "[\"".to_owned(),
                    "9".repeat(10_001),
                    "\",".to_owned(),
                    "9".repeat(10_001),
                    "]".to_owned(),
                ]
                .concat(),
                false,
            ),
            (
                ["[".to_owned(), "9".repeat(10_001), ",\"a\"]".to_owned()].concat(),
                false,
            ),
            ("[\"\\ud83d\\uDE00\"]".to_owned(), true),
            ("[\"\\\\ud800\"]".to_owned(), true),
            ("[\"\\uD7ff\"]".to_owned(), true),
            ("[\"\\ud800\"]".to_owned(), false),
            ("[\"\\uDC00\"]".to_owned(), false),
            ("[\"\\ude00\\ud83d\"]".to_owned(), false),
            ("[\"\\ud83dx\"]".to_owned(), false),
            ("[\"\\uD83D\\u0041\"]".to_owned(), false),
            ("[\"\\n\\ud83d\\ud83d\"]".to_owned(), false),
            ("\"abc".to_owned(), true),
            ("\"abc\\".to_owned(), true),
            (String::new(), true),
        ] {
            assert_eq!(readable(body.as_bytes()), ok, "{body:.40}");
        }
        assert!(from_str::<serde_json::Value>(&"[".repeat(101)).is_err());
    }

    #[derive(Deserialize, Debug, PartialEq)]
    struct Inner {
        id: u8,
    }

    #[derive(Deserialize, Debug)]
    struct Outer {
        name: Option<String>,
        inner: Vec<Inner>,
        raw: Box<RawValue>,
    }

    #[test]
    fn a_struct_is_read_from_an_object_at_every_level() {
        let good = r#"{"name":null,"inner":[{"id":1}],"raw":[1.50, 2],"other":1e999}"#;
        let read: Outer = from_str(good).unwrap();
        assert_eq!(
            (read.name, read.inner, read.raw.get()),
            (None, vec![Inner { id: 1 }], "[1.50, 2]")
        );
        for bad in [
            r#"[null,[{"id":1}],1]"#,
            r#"{"name":null,"inner":[[1]],"raw":1}"#,
            r#"{"name":"a","inner":[],"raw":1} 2"#,
        ] {
            assert!(from_str::<Outer>(bad).is_err(), "{bad}");
        }
    }

    #[test]
    fn a_number_out_of_range_is_no_whole_number_and_refuses_nothing() {
        let digits = "9".repeat(9_999);
        let body = format!(r#"{{"é":[1e999,-{digits},1.7976931348623158e308,7,"1e999"],"b":1.5}}"#);
        assert!(from_str::<serde_json::Value>(&body).is_err());
        let read: serde_json::Value = from_str_untyped(&body).unwrap();
        assert_eq!(read.to_string(), r#"{"b":1.5,"é":[0.5,0.5,0.5,7,"1e999"]}"#);
        for bad in [
            "[+1e999]",
            "[01e999]",
            "[1e999",
            "[infinity]",
            "[1e999,\"\\ud800\"]",
            "[1e999,\"a\\",
        ] {
            assert!(from_str_untyped::<serde_json::Value>(bad).is_err(), "{bad}");
        }
        let long = format!("[{digits}99]");
        assert!(from_str_untyped::<serde_json::Value>(&long).is_err());
        assert_eq!(in_range("[1e999,\"\\"), "[0.5,\"\\");
    }
}
