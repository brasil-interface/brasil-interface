import { describe, expect, it } from "vitest";
import { documentScan } from "../src/index.js";
import { thrown } from "./helpers.js";

const CPF = "17286809725";
const CNPJ = "12.abc.345/01de-35";
const MAX = 1_000_000;

describe("documentScan", () => {
  it("finds each document with its position in code points", () => {
    expect(documentScan.find(`😀 ${CPF}, 😀${CNPJ}`)).toEqual([
      { type: "cpf", value: CPF, start: 2, end: 13 },
      { type: "cnpj", value: "12ABC34501DE35", start: 16, end: 34 },
    ]);
  });

  it("masks each document and keeps the rest", () => {
    expect(documentScan.mask(`a ${CPF}\n${CNPJ} b`)).toBe("a ***.868.097-**\n**.***.***/****-** b");
  });

  it("goes on from the next position after a refused candidate", () => {
    expect(documentScan.find(`172.868.097-26.${CPF}`)).toHaveLength(1);
    expect(documentScan.find("00000000000000 111.111.111-11")).toEqual([]);
  });

  it("refuses what is not text with documentScan.R1", () => {
    for (const value of [undefined, 17286809725, "\uD800a"] as unknown[]) {
      for (const [name, fn] of [
        ["find", documentScan.find],
        ["mask", documentScan.mask],
      ] as const) {
        expect(thrown(() => fn(value as string))).toMatchObject({
          kind: "invalid_input",
          function: `documentScan.${name}`,
          rule: "documentScan.R1",
        });
      }
    }
  });

  it("takes 1,000,000 code points and refuses one more", () => {
    const tail = ` ${CPF}`;
    const text = "😀".repeat(MAX - tail.length) + tail;
    expect(documentScan.find(text)).toMatchObject([{ end: MAX }]);
    expect(thrown(() => documentScan.find(`${text} `))).toMatchObject({ rule: "documentScan.R1" });
  });

  it("answers fast on text full of near matches", () => {
    const start = performance.now();
    expect(documentScan.find("172.868.097-26.".repeat(60_000))).toEqual([]);
    expect(performance.now() - start).toBeLessThan(5000);
  });
});
