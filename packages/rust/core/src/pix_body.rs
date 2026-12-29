//! The reader of the JSON body of a Pix notification, for `pix_payment` and `pix_automatic`. A
//! body that is not a JSON object, a field that is read with the wrong type or empty, and a list
//! that is wrong are `invalid_input`. Fields the function does not read are ignored.

use crate::Error;
use crate::error::invalid_input;
use crate::norm::all_digits;

/// The most code points a body has, counted before it is read (in place of `C-NORM-8`).
const MAX_CODE_POINTS: usize = 1_000_000;

mod json;
#[cfg(test)]
mod tests;

/// A JSON value. Numbers and booleans are `Other`: no field that is read is one of them.
#[derive(Debug, PartialEq)]
pub enum Value {
    Null,
    Other,
    Text(String),
    List(Vec<Self>),
    Object(Object),
}

/// A JSON object, its members in order. A key that comes twice has its last value, as in JavaScript.
#[derive(Debug, PartialEq)]
pub struct Object(Vec<(String, Value)>);

static EMPTY: Object = Object(Vec::new());

impl Object {
    pub fn get(&self, name: &str) -> Option<&Value> {
        self.0
            .iter()
            .rev()
            .find(|(key, _)| key == name)
            .map(|(_, value)| value)
    }

    pub const fn is_empty(&self) -> bool {
        self.0.is_empty()
    }
}

/// The reader of one body: the function it is for, and the rule of the body and of its fields.
pub struct Body {
    function: &'static str,
    rule: &'static str,
}

impl Body {
    pub const fn new(function: &'static str, rule: &'static str) -> Self {
        Self { function, rule }
    }

    pub const fn bad(&self, rule: &'static str) -> Error {
        invalid_input(self.function, rule)
    }

    /// The members of a body that is a JSON object (RFC 8259).
    pub fn parse(&self, text: &str) -> Result<Object, Error> {
        if text.chars().count() > MAX_CODE_POINTS {
            return Err(self.bad(self.rule));
        }
        match json::parse(text) {
            Some(Value::Object(object)) => Ok(object),
            _ => Err(self.bad(self.rule)),
        }
    }

    const fn as_object(value: Option<&Value>) -> Option<&Object> {
        match value {
            Some(Value::Object(object)) => Some(object),
            _ => None,
        }
    }

    /// The object under `name`, which must be there.
    pub fn object<'a>(&self, node: &'a Object, name: &str) -> Result<&'a Object, Error> {
        Self::as_object(node.get(name)).ok_or_else(|| self.bad(self.rule))
    }

    /// The object under `name`, or an empty one when it is absent or null.
    pub fn child<'a>(&self, node: &'a Object, name: &str) -> Result<&'a Object, Error> {
        match node.get(name) {
            None | Some(Value::Null) => Ok(&EMPTY),
            _ => self.object(node, name),
        }
    }

    /// The objects of the list under `name`, or `None` when it is absent or null. A value that is
    /// not a list breaks `rule`; an item that is not an object breaks the rule of the body.
    pub fn list<'a>(
        &self,
        node: &'a Object,
        name: &str,
        rule: &'static str,
    ) -> Result<Option<Vec<&'a Object>>, Error> {
        match node.get(name) {
            None | Some(Value::Null) => Ok(None),
            Some(Value::List(items)) => items
                .iter()
                .map(|item| Self::as_object(Some(item)).ok_or_else(|| self.bad(self.rule)))
                .collect::<Result<Vec<_>, _>>()
                .map(Some),
            Some(_) => Err(self.bad(rule)),
        }
    }

    /// The objects of the list under `name`, which must be there. `rule` is for an absent list too.
    pub fn required_list<'a>(
        &self,
        node: &'a Object,
        name: &str,
        rule: &'static str,
    ) -> Result<Vec<&'a Object>, Error> {
        self.list(node, name, rule)?.ok_or_else(|| self.bad(rule))
    }

    /// The text under `name`, or `None` when it is absent or null. Text that is empty, or not text,
    /// is wrong.
    pub fn optional<'a>(&self, node: &'a Object, name: &str) -> Result<Option<&'a str>, Error> {
        match node.get(name) {
            None | Some(Value::Null) => Ok(None),
            Some(Value::Text(text)) if !text.is_empty() => Ok(Some(text.as_str())),
            Some(_) => Err(self.bad(self.rule)),
        }
    }

    /// The text under `name`, which must be there.
    pub fn text<'a>(&self, node: &'a Object, name: &str) -> Result<&'a str, Error> {
        self.optional(node, name)?
            .ok_or_else(|| self.bad(self.rule))
    }

    /// The amount under `name` as it comes, or `None`, when it is one: 1 to 10 digits, a point and
    /// two places (`pixPayment.R5`).
    pub fn optional_amount<'a>(
        &self,
        node: &'a Object,
        name: &str,
    ) -> Result<Option<&'a str>, Error> {
        match self.optional(node, name)? {
            Some(text) if !is_amount(text) => Err(self.bad(self.rule)),
            value => Ok(value),
        }
    }

    /// The amount under `name`, which must be there.
    pub fn amount<'a>(&self, node: &'a Object, name: &str) -> Result<&'a str, Error> {
        self.optional_amount(node, name)?
            .ok_or_else(|| self.bad(self.rule))
    }
}

/// Whether the text is an amount in reais: 1 to 10 digits, a point and two places.
fn is_amount(text: &str) -> bool {
    text.split_once('.').is_some_and(|(whole, places)| {
        (1..=10).contains(&whole.len())
            && all_digits(whole)
            && places.len() == 2
            && all_digits(places)
    })
}
