import { describe, expect, it } from "vitest";
import { jsonOf } from "../src/http.js";
import { readable } from "../src/json.js";

/** Each body, and whether it may be parsed. */
const BODIES: [string, boolean][] = [
  ["[".repeat(100) + "]".repeat(100), true],
  ["[".repeat(101) + "]".repeat(101), false],
  [`${'{"a":'.repeat(101)}1${"}".repeat(101)}`, false],
  [`[${"[],".repeat(101)}1]`, true],
  [`["${"[".repeat(101)}"]`, true],
  [`["\\"${"[".repeat(101)}\\\\"]`, true],
  [`[${"9".repeat(10_000)}]`, true],
  [`[${"9".repeat(10_001)}]`, false],
  ["9".repeat(10_001), false],
  [`["${"9".repeat(10_001)}"]`, true],
  [`["${"9".repeat(10_001)}",${"9".repeat(10_001)}]`, false],
  [`[${"9".repeat(10_001)},"a"]`, false],
  ['["\\ud83d\\uDE00"]', true],
  ['["\\\\ud800"]', true],
  ['["\\uD7ff"]', true],
  ['["\\ud800"]', false],
  ['["\\uDC00"]', false],
  ['["\\ude00\\ud83d"]', false],
  ['["\\ud83dx"]', false],
  ['["\\uD83D\\u0041"]', false],
  ['["\\n\\ud83d\\ud83d"]', false],
  ['"abc', true],
  ['"abc\\', true],
  ["", true],
];

describe("the checks before a body is parsed (DEC-800, DEC-801)", () => {
  it("allows 100 levels, 10 000 characters of a number, and no lone surrogate", () => {
    for (const [body, ok] of BODIES) {
      expect(readable(body), body.slice(0, 40)).toBe(ok);
    }
  });

  it("reads a body that is not allowed as no JSON, with and without its numbers as text", () => {
    const deep = "[".repeat(101) + "]".repeat(101);
    expect(jsonOf(deep)).toBeUndefined();
    expect(jsonOf(deep, true)).toBeUndefined();
  });
});
