/// The checks of a JSON body before it is parsed: its nesting, its numbers and
/// its escapes (DEC-800, DEC-801).
library;

const int _maxDepth = 100;
const int _maxNumber = 10000;
const int _quote = 0x22;
const int _backslash = 0x5c;

final RegExp _surrogate = RegExp(r'\\u[dD][89a-fA-F]');
// An escape: a surrogate pair, a surrogate alone (group 1), or any other.
final RegExp _escape = RegExp(
  r'\\(?:u[dD][89abAB][0-9a-fA-F]{2}\\u[dD][c-fC-F][0-9a-fA-F]{2}|(u[dD][89a-fA-F])|.)',
  dotAll: true,
);

/// Whether a body may be parsed. It does not say that the body is JSON.
bool readable(String text) =>
    _withinLimits(text) &&
    !(_surrogate.hasMatch(text) &&
        _escape.allMatches(text).any((m) => m[1] != null));

/// Whether lists and objects nest at most 100 levels deep, and no number has
/// over 10 000 characters (DEC-800).
bool _withinLimits(String text) {
  var depth = 0;
  var number = 0;
  var at = 0;
  while (at < text.length) {
    final code = text.codeUnitAt(at);
    number = _isNumber(code) ? number + 1 : 0;
    depth += _step(code);
    if (depth > _maxDepth || number > _maxNumber) return false;
    at = code == _quote ? _stringEnd(text, at) : at + 1;
  }
  return true;
}

/// Whether a character is one that numbers are written with.
bool _isNumber(int code) => switch (code) {
  >= 0x30 && <= 0x39 || 0x2b || 0x2d || 0x2e || 0x45 || 0x65 => true,
  _ => false,
};

/// The index after the string that opens at [start], or the end of a text that
/// never closes it.
int _stringEnd(String text, int start) {
  var at = start + 1;
  while (at < text.length) {
    final code = text.codeUnitAt(at);
    if (code == _quote) return at + 1;
    at += code == _backslash ? 2 : 1;
  }
  return text.length;
}

/// The step in depth a character makes: `[` and `{` open, `]` and `}` close.
int _step(int code) => switch (code) {
  0x5b || 0x7b => 1,
  0x5d || 0x7d => -1,
  _ => 0,
};
