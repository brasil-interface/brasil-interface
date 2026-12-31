/** The checks of a JSON body before it is parsed: its nesting, its numbers and its escapes (DEC-800, DEC-801). */

const MAX_DEPTH = 100;
// What counts outside a string: a quote, a bracket, or a number of over 10 000 characters. The lookbehind makes it try a
// number only where one starts, so that its time grows with the body alone.
const OUTSIDE = /["[\]{}]|(?<![-+.0-9eE])[-+.0-9eE]{10001}/gu;
// An escape: a surrogate pair, a surrogate alone (group 1), or any other.
const ESCAPE =
  /\\(?:u[dD][89abAB][0-9a-fA-F]{2}\\u[dD][c-fC-F][0-9a-fA-F]{2}|(u[dD][89a-fA-F])|.)/gsu;
const SURROGATE = /\\u[dD][89a-fA-F]/u;

const QUOTE = 0x22;
const BACKSLASH = 0x5c;

/** The index after the string that opens at `start`, or the end of the text when it never closes. */
function stringEnd(text: string, start: number): number {
  let at = start + 1;
  while (at < text.length) {
    const code = text.charCodeAt(at);
    if (code === QUOTE) {
      return at + 1;
    }
    at += code === BACKSLASH ? 2 : 1;
  }
  return at;
}

/** The step in depth a character outside a string makes: `[` and `{` open, `]` and `}` close. */
function step(code: number): number {
  if (code === 0x5b || code === 0x7b) {
    return 1;
  }
  return code === 0x5d || code === 0x7d ? -1 : 0;
}

/** Whether lists and objects nest at most 100 levels deep, and no number has over 10 000 characters (DEC-800). */
function withinLimits(text: string): boolean {
  const outside = new RegExp(OUTSIDE);
  let depth = 0;
  for (let found = outside.exec(text); found !== null; found = outside.exec(text)) {
    const code = text.charCodeAt(found.index);
    if (code === QUOTE) {
      outside.lastIndex = stringEnd(text, found.index);
    } else {
      depth += step(code);
      if (depth > MAX_DEPTH || found[0].length > 1) {
        return false;
      }
    }
  }
  return true;
}

/** Whether an escape writes a surrogate with no partner (DEC-801). */
function hasLoneSurrogate(text: string): boolean {
  if (!SURROGATE.test(text)) {
    return false;
  }
  for (const [, alone] of text.matchAll(ESCAPE)) {
    if (alone !== undefined) {
      return true;
    }
  }
  return false;
}

/** Whether a body may be parsed (DEC-800, DEC-801). It does not say that the body is JSON. */
export function readable(text: string): boolean {
  return withinLimits(text) && !hasLoneSurrogate(text);
}
