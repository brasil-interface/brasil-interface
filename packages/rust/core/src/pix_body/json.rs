//! A strict JSON reader (RFC 8259) for the bodies of the Pix notifications. It reads each byte
//! once, keeps the text of strings and the members of objects, and checks numbers without keeping
//! them: no field that is read is a number.

use super::{Object, Value};

/// The deepest nesting of objects and lists: an object at the top is level 1 (`pixPayment.R5`).
const MAX_DEPTH: usize = 64;

/// The value of a whole text, with spaces around it allowed. `None` for any text that is not JSON.
pub(super) fn parse(text: &str) -> Option<Value> {
    let mut reader = Reader {
        source: text,
        at: 0,
    };
    let value = reader.value(0)?;
    reader.space();
    (reader.at == reader.source.len()).then_some(value)
}

struct Reader<'a> {
    source: &'a str,
    at: usize,
}

impl Reader<'_> {
    fn peek(&self) -> Option<u8> {
        self.source.as_bytes().get(self.at).copied()
    }

    fn eat(&mut self, byte: u8) -> bool {
        let found = self.peek() == Some(byte);
        self.at += usize::from(found);
        found
    }

    /// The spaces of JSON: space, tab, line feed and carriage return.
    fn space(&mut self) {
        while matches!(self.peek(), Some(b' ' | b'\t' | b'\n' | b'\r')) {
            self.at += 1;
        }
    }

    /// A value inside a container at `level`: a container inside it is one level deeper.
    fn value(&mut self, level: usize) -> Option<Value> {
        self.space();
        match self.peek()? {
            b'{' => self.object(level + 1),
            b'[' => self.list(level + 1),
            b'"' => self.string().map(Value::Text),
            b't' => self.word(b"true").map(|()| Value::Other),
            b'f' => self.word(b"false").map(|()| Value::Other),
            b'n' => self.word(b"null").map(|()| Value::Null),
            b'-' | b'0'..=b'9' => self.number().map(|()| Value::Other),
            _ => None,
        }
    }

    fn object(&mut self, level: usize) -> Option<Value> {
        if level > MAX_DEPTH {
            return None;
        }
        self.at += 1;
        let mut members = Vec::new();
        self.space();
        if self.eat(b'}') {
            return Some(Value::Object(Object(members)));
        }
        loop {
            self.space();
            if self.peek()? != b'"' {
                return None;
            }
            let key = self.string()?;
            self.space();
            if !self.eat(b':') {
                return None;
            }
            members.push((key, self.value(level)?));
            self.space();
            if !self.eat(b',') {
                return self.eat(b'}').then_some(Value::Object(Object(members)));
            }
        }
    }

    fn list(&mut self, level: usize) -> Option<Value> {
        if level > MAX_DEPTH {
            return None;
        }
        self.at += 1;
        let mut items = Vec::new();
        self.space();
        if self.eat(b']') {
            return Some(Value::List(items));
        }
        loop {
            items.push(self.value(level)?);
            self.space();
            if !self.eat(b',') {
                return self.eat(b']').then_some(Value::List(items));
            }
        }
    }

    /// A string from its opening quote, with its escapes decoded. A control character is refused.
    fn string(&mut self) -> Option<String> {
        self.at += 1;
        let mut text = String::new();
        loop {
            let start = self.at;
            while self
                .peek()
                .is_some_and(|b| b != b'"' && b != b'\\' && b >= 0x20)
            {
                self.at += 1;
            }
            // The run ends at an ASCII byte, so it is whole characters of the text.
            // The run starts and ends at ASCII bytes, so it is whole characters of the source.
            text.push_str(self.source.get(start..self.at).unwrap_or_default());
            match self.peek()? {
                b'"' => {
                    self.at += 1;
                    return Some(text);
                }
                b'\\' => {
                    self.at += 1;
                    text.push(self.escape()?);
                }
                _ => return None,
            }
        }
    }

    /// The character of an escape after its backslash.
    fn escape(&mut self) -> Option<char> {
        let byte = self.peek()?;
        self.at += 1;
        Some(match byte {
            b'"' => '"',
            b'\\' => '\\',
            b'/' => '/',
            b'b' => '\u{8}',
            b'f' => '\u{c}',
            b'n' => '\n',
            b'r' => '\r',
            b't' => '\t',
            b'u' => return self.unicode(),
            _ => return None,
        })
    }

    /// The character of `\uXXXX`. A surrogate needs the low half that follows it; a lone one is not
    /// a character, so it is refused.
    fn unicode(&mut self) -> Option<char> {
        let high = self.hex4()?;
        let code = if (0xD800..=0xDBFF).contains(&high) {
            if !(self.eat(b'\\') && self.eat(b'u')) {
                return None;
            }
            let low = self.hex4()?;
            if !(0xDC00..=0xDFFF).contains(&low) {
                return None;
            }
            0x10000 + ((high - 0xD800) << 10) + (low - 0xDC00)
        } else {
            high
        };
        char::from_u32(code)
    }

    fn hex4(&mut self) -> Option<u32> {
        let digits = self.source.as_bytes().get(self.at..self.at + 4)?;
        let number = digits
            .iter()
            .try_fold(0, |n, &b| Some(n * 16 + char::from(b).to_digit(16)?))?;
        self.at += 4;
        Some(number)
    }

    /// A number of JSON: an optional sign, no leading zero, a fraction and an exponent if any.
    fn number(&mut self) -> Option<()> {
        self.eat(b'-');
        match self.peek()? {
            b'0' => self.at += 1,
            b'1'..=b'9' => {
                self.digits();
            }
            _ => return None,
        }
        if self.eat(b'.') && self.digits() == 0 {
            return None;
        }
        if matches!(self.peek(), Some(b'e' | b'E')) {
            self.at += 1;
            if !self.eat(b'+') {
                self.eat(b'-');
            }
            if self.digits() == 0 {
                return None;
            }
        }
        Some(())
    }

    /// The digits from here, and how many there are.
    fn digits(&mut self) -> usize {
        let start = self.at;
        while matches!(self.peek(), Some(b'0'..=b'9')) {
            self.at += 1;
        }
        self.at - start
    }

    fn word(&mut self, word: &[u8]) -> Option<()> {
        let rest = self.source.as_bytes().get(self.at..).unwrap_or_default();
        if rest.starts_with(word) {
            self.at += word.len();
            return Some(());
        }
        None
    }
}
