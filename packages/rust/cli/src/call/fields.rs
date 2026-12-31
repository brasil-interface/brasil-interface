//! The fields of a record argument, read by the generated code.

use serde_json::{Map, Value};

use super::{Failure, NOT_AN_INTEGER, whole};

/// The fields of a record argument.
pub struct Fields<'a> {
    pub(super) function: &'a str,
    pub(super) values: &'a Map<String, Value>,
    pub(super) rule: &'static str,
}

impl Fields<'_> {
    /// The same fields, for one that breaks a rule of its own.
    #[must_use]
    pub const fn ruled(&self, rule: &'static str) -> Self {
        Self { rule, ..*self }
    }

    /// Refuses a field the record does not have (C-OPT-1).
    pub fn only(&self, names: &[&str]) -> Result<(), Failure> {
        let unknown = self.values.keys().find(|k| !names.contains(&k.as_str()));
        unknown.map_or(Ok(()), |name| {
            Err(self.refuse(name, "C-OPT-1", format!("unknown field {name}")))
        })
    }

    /// A string field.
    pub fn required(&self, name: &str) -> Result<String, Failure> {
        let text = self.optional(name)?;
        text.ok_or_else(|| self.refuse(name, self.rule, format!("missing field {name}")))
    }

    /// A string field, `None` when it is absent or null.
    pub fn optional(&self, name: &str) -> Result<Option<String>, Failure> {
        match self.values.get(name) {
            None | Some(Value::Null) => Ok(None),
            Some(Value::String(text)) => Ok(Some(text.clone())),
            Some(_) => Err(self.refuse(name, self.rule, format!("field {name} is not a string"))),
        }
    }

    /// An integer field, `None` when it is absent or null.
    pub fn optional_int(&self, name: &str) -> Result<Option<i64>, Failure> {
        match self.values.get(name) {
            None | Some(Value::Null) => Ok(None),
            Some(value) => whole(value).map(Some).ok_or_else(|| {
                self.refuse(name, self.rule, format!("field {name} {NOT_AN_INTEGER}"))
            }),
        }
    }

    /// A list of records each read by `parse`, `None` when it is absent or null.
    pub fn optional_records<T>(
        &self,
        name: &str,
        parse: impl Fn(&Fields<'_>) -> Result<T, Failure>,
    ) -> Result<Option<Vec<T>>, Failure> {
        let items = match self.values.get(name) {
            None | Some(Value::Null) => return Ok(None),
            Some(Value::Array(items)) => items,
            Some(_) => {
                return Err(self.refuse(name, self.rule, format!("field {name} is not a list")));
            }
        };
        let read = |item: &Value| {
            let values = item.as_object().ok_or_else(|| {
                self.refuse(name, self.rule, format!("entry in {name} is not an object"))
            })?;
            parse(&Fields { values, ..*self })
        };
        items.iter().map(read).collect::<Result<_, _>>().map(Some)
    }

    /// An integer field, naming `self.rule` when missing or not an integer.
    pub fn required_int(&self, name: &str) -> Result<i64, Failure> {
        self.values.get(name).map_or_else(
            || Err(self.refuse(name, self.rule, format!("missing field {name}"))),
            |value| {
                whole(value).ok_or_else(|| {
                    self.refuse(name, self.rule, format!("field {name} {NOT_AN_INTEGER}"))
                })
            },
        )
    }

    /// An enum field whose value is not one of its choices.
    #[must_use]
    pub fn bad_choice(&self, name: &str, value: &str) -> Failure {
        self.refuse(name, self.rule, format!("field {name} cannot be {value}"))
    }

    fn refuse(&self, name: &str, rule: &'static str, message: String) -> Failure {
        Failure::naming(self.function, name, rule, message)
    }
}
