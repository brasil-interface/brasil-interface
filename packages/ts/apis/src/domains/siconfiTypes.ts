import type { ClientOptions } from "../http.js";

/** Report type for RREO and RGF queries (DEC-523). */
export type StatementType = "standard" | "simplified";

/** Periodicity for RGF queries (DEC-523). */
export type Periodicity = "quadrimestral" | "semestral";

/** Options of RREO queries (siconfi.R4, siconfi.R7, siconfi.R9). */
export interface GetRreoOptions extends ClientOptions {
  readonly statementType?: StatementType;
  readonly annex?: string;
}

/** Options of RGF queries (siconfi.R5, siconfi.R7, siconfi.R9). */
export interface GetRgfOptions extends ClientOptions {
  readonly periodicity?: Periodicity;
  readonly statementType?: StatementType;
  readonly annex?: string;
}

/** Options of DCA queries (siconfi.R6, siconfi.R7, siconfi.R9). */
export interface GetDcaOptions extends ClientOptions {
  readonly annex?: string;
}

/** One federative entity from SICONFI `/entes` (siconfi.R3). */
export interface SiconfiEntity {
  readonly ibgeCode: number;
  readonly name: string;
  readonly isCapital: boolean;
  readonly region: string;
  readonly uf: string | null;
  readonly sphere: string;
  readonly year: number;
  readonly population: number;
  readonly cnpj: string;
}

/** One row from SICONFI `/rreo` (siconfi.R4). */
export interface RreoEntry {
  readonly year: number;
  readonly statementType: string;
  readonly period: number;
  readonly periodicity: string;
  readonly institution: string;
  readonly ibgeCode: number;
  readonly uf: string;
  readonly population: number;
  readonly annex: string;
  readonly sphere: string;
  readonly label: string;
  readonly column: string;
  readonly accountCode: string;
  readonly account: string;
  readonly value: string;
}

/** One row from SICONFI `/rgf` (siconfi.R5). */
export interface RgfEntry {
  readonly year: number;
  readonly period: number;
  readonly periodicity: string;
  readonly institution: string;
  readonly ibgeCode: number;
  readonly uf: string;
  readonly power: string;
  readonly population: number;
  readonly annex: string;
  readonly sphere: string;
  readonly label: string;
  readonly column: string;
  readonly accountCode: string;
  readonly account: string;
  readonly value: string;
}

/** One row from SICONFI `/dca` (siconfi.R6). */
export interface DcaEntry {
  readonly year: number;
  readonly institution: string;
  readonly ibgeCode: number;
  readonly uf: string;
  readonly annex: string;
  readonly label: string;
  readonly column: string;
  readonly accountCode: string;
  readonly account: string;
  readonly value: string;
  readonly population: number;
}
