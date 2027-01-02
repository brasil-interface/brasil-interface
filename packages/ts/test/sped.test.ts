import { describe, expect, it } from "vitest";
import { BrasilInterfaceError, sped } from "../src/index.js";
import { thrown } from "./helpers.js";

/** Every message starts with the function and says something. */
const MESSAGE = /^sped\.checkStructure: ./u;

/** The line, register and code of each issue of a file. */
function issuesOf(...lines: string[]): unknown[] {
  return sped
    .checkStructure(lines.join("\n"))
    .issues.map(({ line, register, code }) => [line, register, code]);
}

describe("sped", () => {
  it("accepts a valid minimal SPED envelope", () => {
    const content = [
      "|0000|018|0|01062026|30062026|EMPRESA EXEMPLO|",
      "|9900|0000|1|",
      "|9900|9900|4|",
      "|9900|9990|1|",
      "|9900|9999|1|",
      "|9990|6|",
      "|9999|7|",
      "",
    ].join("\n");
    expect(sped.checkStructure(content)).toEqual({ valid: true, lineCount: 7, issues: [] });
  });

  it("detects count and date range mismatches", () => {
    const content = "|0000|018|0|30062026|01062026|EMPRESA EXEMPLO|\n|9999|9|\n";
    const res = sped.checkStructure(content);
    expect(res.valid).toBe(false);
    expect(res.issues.map((i) => i.code)).toEqual(["invalid_date_range", "line_count_mismatch"]);
  });

  it("rejects empty input", () => {
    expect(() => sped.checkStructure("")).toThrow(BrasilInterfaceError);
    expect(() => sped.checkStructure(null as never)).toThrow(BrasilInterfaceError);
  });

  it("covers framing, register, block closer, 9900, and date edge cases", () => {
    const crlf = "|0000|018|0|29022000|29022000|\r\n|0001|0|\r\n|0990|3|\r\n|9999|4|\r\n";
    expect(sped.checkStructure(crlf).valid).toBe(true);

    expect(sped.checkStructure("|0000|018|0|28021900|01031900|\n|9999|2|").valid).toBe(true);
    expect(sped.checkStructure("|0000|\n|9999|2|").valid).toBe(true);
    expect(sped.checkStructure("|0000|\n|9900|\n|9990|\n|9999|").valid).toBe(false);

    const noParsed = sped.checkStructure("no pipes\n|\n|ab00|x|");
    expect(noParsed.issues.map((i) => i.code)).toEqual([
      "bad_framing",
      "bad_framing",
      "bad_register",
      "missing_opening",
      "missing_closing",
    ]);

    const badDates = ["29022025", "01010000", "01002026", "01132026", "00012026"];
    for (const d of badDates) {
      expect(sped.checkStructure(`|0000|018|0|${d}|01062026|\n|9999|2|`).issues[0]?.code).toBe(
        "invalid_date_range",
      );
    }

    const counts = [
      "|0000|018|0|01062026|30062026|",
      "|0990|9|",
      "|9900|0000|1|",
      "|9900|0000|1|",
      "|9900|C100|abc|",
      "|9990|9|",
      "|9999|x|",
    ].join("\n");
    const codes = sped.checkStructure(counts).issues.map((i) => i.code);
    expect(codes).toContain("block_count_mismatch");
    expect(codes).toContain("duplicate_register_count");
    expect(codes).toContain("register_count_mismatch");
    expect(codes).toContain("block9_count_mismatch");
    expect(codes).toContain("line_count_mismatch");
    expect(codes).toContain("missing_register_count");
  });

  it("names the rule of a file that is not text or is blank", () => {
    for (const value of ["", " \n\t", null]) {
      expect(thrown(() => sped.checkStructure(value as string))).toMatchObject({
        kind: "invalid_input",
        function: "sped.checkStructure",
        message: expect.stringMatching(MESSAGE),
        rule: "sped.R1",
      });
    }
  });

  it.each(["C100|x|", "|C100|x", "C100", "|", ""])(
    "reports bad framing for the line %o, which has no pipe at one end",
    (line) => {
      expect(issuesOf("|0000|", line, "|9999|3|")).toEqual([[2, "", "bad_framing"]]);
    },
  );

  it.each(["C10", "C1000", "xC100", "C100x", "c100", "C-10", ""])(
    "reports %o as a bad register",
    (register) => {
      expect(issuesOf("|0000|", `|${register}|x|`, "|9999|3|")).toEqual([
        [2, register, "bad_register"],
      ]);
    },
  );

  it("needs 0000 on the first line and 9999 on the last", () => {
    expect(issuesOf("|0001|0|", "|9999|2|")).toEqual([[1, "0001", "missing_opening"]]);
    expect(issuesOf("x", "|0000|", "|9999|3|")).toEqual([
      [1, "", "bad_framing"],
      [1, "0000", "missing_opening"],
    ]);
    expect(issuesOf("|0000|", "|0001|0|")).toEqual([[2, "0001", "missing_closing"]]);
    expect(issuesOf("|0000|", "|9999|3|", "x")).toEqual([
      [3, "", "bad_framing"],
      [3, "9999", "missing_closing"],
    ]);
    expect(issuesOf("x")).toEqual([
      [1, "", "bad_framing"],
      [1, "", "missing_opening"],
      [1, "", "missing_closing"],
    ]);
  });

  it("takes only digits as a count, also when the count is 1", () => {
    for (const count of ["", "x", "1x", "x1", "-1", "1.0"]) {
      expect(issuesOf("|0000|", `|C990|${count}|`, "|9999|3|")).toEqual([
        [2, "C990", "block_count_mismatch"],
      ]);
      expect(issuesOf(`|9999|${count}|`)).toEqual([
        [1, "9999", "missing_opening"],
        [1, "9999", "line_count_mismatch"],
      ]);
      expect(
        issuesOf("|0000|", `|9900|0000|${count}|`, "|9900|9900|3|", "|9900|9999|1|", "|9999|5|"),
      ).toEqual([[2, "9900", "register_count_mismatch"]]);
    }
    expect(issuesOf("|0000|", "|C990|1|", "|9999|3|")).toEqual([]);
  });

  it("lists each register without a 9900 row, in register order", () => {
    expect(issuesOf("|0000|", "|C100|", "|0001|", "|9900|9900|1|", "|9999|5|")).toEqual([
      [0, "0000", "missing_register_count"],
      [0, "0001", "missing_register_count"],
      [0, "9999", "missing_register_count"],
      [0, "C100", "missing_register_count"],
    ]);
  });

  it.each(["31042026", "31062026", "31092026", "31112026", "29022023", "29022100", "01132026"])(
    "reports %s, a day that does not exist, as either end of the period",
    (day) => {
      const issue = [[1, "0000", "invalid_date_range"]];
      expect(issuesOf(`|0000|018|0|${day}|31129999|`, "|9999|2|")).toEqual(issue);
      expect(issuesOf(`|0000|018|0|01010001|${day}|`, "|9999|2|")).toEqual(issue);
    },
  );

  it.each(["30042026", "30062026", "30092026", "30112026", "31122026", "29022024", "29022000"])(
    "takes %s, the last day of its month, as a period of one day",
    (day) => {
      expect(issuesOf(`|0000|018|0|${day}|${day}|`, "|9999|2|")).toEqual([]);
    },
  );

  it("does not check a period that is not written with 8 digits", () => {
    for (const day of ["300620261", "130062026", "3006202", "30/06/26", ""]) {
      expect(issuesOf(`|0000|018|0|${day}|01012026|`, "|9999|2|")).toEqual([]);
      expect(issuesOf(`|0000|018|0|31129999|${day}|`, "|9999|2|")).toEqual([]);
    }
  });
});
