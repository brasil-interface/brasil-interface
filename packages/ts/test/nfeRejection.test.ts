import { describe, expect, it } from "vitest";
import { nfeRejection } from "../src/index.js";

describe("nfeRejection", () => {
  it("validates known cStat codes and rejects malformed or unknown values", () => {
    expect(nfeRejection.isValid("100")).toBe(true);
    expect(nfeRejection.isValid("204")).toBe(true);
    expect(nfeRejection.isValid("301")).toBe(true);
    expect(nfeRejection.isValid(" 204 ")).toBe(true);
    expect(nfeRejection.isValid("2 04")).toBe(true);
    expect(nfeRejection.isValid("1000")).toBe(true);
    expect(nfeRejection.isValid("1368")).toBe(true);
    expect(nfeRejection.isValid("1 000")).toBe(true);
    expect(nfeRejection.isValid("000")).toBe(false);
    expect(nfeRejection.isValid("20")).toBe(false);
    expect(nfeRejection.isValid("2040")).toBe(false);
    expect(nfeRejection.isValid("20400")).toBe(false);
    expect(nfeRejection.isValid("20A")).toBe(false);
    expect(nfeRejection.isValid("")).toBe(false);
  });

  it("returns code, category, and official message for known codes", () => {
    expect(nfeRejection.get("100")).toEqual({
      code: "100",
      category: "processing",
      message: "Autorizado o uso da NF-e",
      fix: null,
    });
    expect(nfeRejection.get("204")).toEqual({
      code: "204",
      category: "rejected",
      message: "Rejeição: Duplicidade de NF-e [nRec:999999999999999]",
      fix: "Consulte a chave de acesso na SEFAZ; esta numeração e série já foi autorizada anteriormente.",
    });
    expect(nfeRejection.get("301")).toEqual({
      code: "301",
      category: "denied",
      message: "Uso Denegado: Irregularidade fiscal do emitente",
      fix: "Regularize a situação cadastral do emitente junto à SEFAZ da UF antes de emitir novas notas.",
    });
    expect(nfeRejection.get("1000")?.category).toBe("rejected");
    expect(nfeRejection.get("1368")?.category).toBe("rejected");
    expect(nfeRejection.get("000")).toBeNull();
    expect(nfeRejection.get("")).toBeNull();
  });
});
