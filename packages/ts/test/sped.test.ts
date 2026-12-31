import { describe, expect, it } from "vitest";
import { BrasilInterfaceError, sped } from "../src/index.js";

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
});
