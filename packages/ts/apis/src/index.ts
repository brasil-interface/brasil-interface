export * as aneel from "./domains/aneel.js";
export * as bcbFocus from "./domains/bcbFocus.js";
export * as bcbPtax from "./domains/bcbPtax.js";
export * as bcbRates from "./domains/bcbRates.js";
export * as bcbSgs from "./domains/bcbSgs.js";
export * as bndes from "./domains/bndes.js";
export * as brasilApi from "./domains/brasilApi.js";
export * as camara from "./domains/camara.js";
export * as cep from "./domains/cep.js";
export * as govbr from "./domains/govbr.js";
export * as ibge from "./domains/ibge.js";
export * as ipeadata from "./domains/ipeadata.js";
export * as senado from "./domains/senado.js";
export * as siconfi from "./domains/siconfi.js";
export * as tcu from "./domains/tcu.js";
export * as pncp from "./domains/pncp.js";
export * as tceSp from "./domains/tceSp.js";
export * as ibgeSidra from "./domains/ibgeSidra.js";
export * as transferegov from "./domains/transferegov.js";
export { type ApiErrorKind, BrasilInterfaceApiError } from "./errors.js";
export type { ClientOptions } from "./http.js";

/** The spec version this package implements (C-VER-1). Matches `specVersion` in `spec/catalog/catalog.json`. */
export const SPEC_VERSION = "0.1.0";
