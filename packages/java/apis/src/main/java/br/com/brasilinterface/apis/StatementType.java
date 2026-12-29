package br.com.brasilinterface.apis;

/** Statement type for SICONFI RREO and RGF reports (DEC-523). */
public enum StatementType {
  /** Standard statement ({@code RREO} or {@code RGF}). */
  STANDARD,
  /** Simplified statement ({@code RREO Simplificado} or {@code RGF Simplificado}). */
  SIMPLIFIED
}
