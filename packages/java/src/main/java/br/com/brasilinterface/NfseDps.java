package br.com.brasilinterface;

import java.util.regex.Pattern;
import org.jspecify.annotations.Nullable;

/** National NFS-e DPS 45-character identifier (TSIdDPS, v1.01 and v1.02; nfseDps.R1 to R3). */
public final class NfseDps {
  private static final Normalise.Shape SHAPE =
      new Normalise.Shape(
          " ",
          true,
          Pattern.compile("DPS[0-9]{7}(?:1000[0-9]{11}|2[0-9A-Z]{14})[0-9]{20}"),
          "nfseDps.R1");
  private static final Pattern SEVEN_DIGITS = Pattern.compile("[0-9]{7}");
  private static final Pattern ELEVEN_DIGITS = Pattern.compile("[0-9]{11}");
  private static final Pattern FOURTEEN_ALNUM = Pattern.compile("[0-9A-Z]{14}");
  private static final Pattern SERIES_DIGITS = Pattern.compile("[0-9]{1,5}");
  private static final Pattern NUMBER_DIGITS = Pattern.compile("[0-9]{1,15}");

  private NfseDps() {}

  /** Fields required to build an NFS-e Nacional DPS identifier (nfseDps.R3). */
  public record NfseDpsIdInput(
      @Nullable String municipalityCode,
      @Nullable String inscType,
      @Nullable String insc,
      @Nullable String series,
      @Nullable String number) {}

  /** Parsed fields of an NFS-e Nacional DPS identifier (TSIdDPS, nfseDps.R2). */
  public record NfseDpsIdInfo(
      String municipalityCode, String inscType, String insc, String series, String number) {}

  /** Whether {@code value} is a valid 45-char NFS-e Nacional DPS identifier (nfseDps.R1). */
  public static boolean isValidId(@Nullable String value) {
    return Normalise.canonical(value, SHAPE).isPresent();
  }

  /** Parses a valid 45-char DPS identifier into its fields (nfseDps.R1, nfseDps.R2). */
  public static NfseDpsIdInfo parseId(@Nullable String value) {
    String s = Normalise.require("nfseDps.parseId", value, SHAPE);
    String municipalityCode = s.substring(3, 10);
    String inscType = s.substring(10, 11);
    String rawInsc = s.substring(11, 25);
    String insc = "1".equals(inscType) ? rawInsc.substring(3) : rawInsc;
    String series = s.substring(25, 30);
    String number = s.substring(30, 45);
    return new NfseDpsIdInfo(municipalityCode, inscType, insc, series, number);
  }

  /** Builds a 45-char NFS-e Nacional DPS identifier from its fields (nfseDps.R3). */
  public static String buildId(@Nullable NfseDpsIdInput fields) {
    if (fields == null
        || fields.municipalityCode() == null
        || fields.inscType() == null
        || fields.insc() == null
        || fields.series() == null
        || fields.number() == null) {
      throw invalidBuild("all DPS identifier fields must be strings");
    }
    String mun = Normalise.trim(fields.municipalityCode());
    String tp = Normalise.trim(fields.inscType());
    String doc = foldUpper(Normalise.trim(fields.insc()));
    String ser = Normalise.trim(fields.series());
    String num = Normalise.trim(fields.number());

    if (!SEVEN_DIGITS.matcher(mun).matches()) {
      throw invalidBuild("invalid municipalityCode");
    }
    String paddedInsc;
    if ("1".equals(tp)) {
      if (!ELEVEN_DIGITS.matcher(doc).matches()) {
        throw invalidBuild("invalid CPF insc");
      }
      paddedInsc = "000" + doc;
    } else if ("2".equals(tp)) {
      if (!FOURTEEN_ALNUM.matcher(doc).matches()) {
        throw invalidBuild("invalid CNPJ insc");
      }
      paddedInsc = doc;
    } else {
      throw invalidBuild("invalid inscType");
    }
    if (!SERIES_DIGITS.matcher(ser).matches() || !NUMBER_DIGITS.matcher(num).matches()) {
      throw invalidBuild("invalid series or number");
    }
    return "DPS" + mun + tp + paddedInsc + padLeft(ser, 5) + padLeft(num, 15);
  }

  private static String foldUpper(String s) {
    StringBuilder out = new StringBuilder(s.length());
    for (int i = 0; i < s.length(); i++) {
      char c = s.charAt(i);
      out.append(c >= 'a' && c <= 'z' ? (char) (c - 32) : c);
    }
    return out.toString();
  }

  private static String padLeft(String s, int length) {
    return "0".repeat(length - s.length()) + s;
  }

  private static BrasilInterfaceException invalidBuild(String message) {
    return new BrasilInterfaceException(
        ErrorKind.INVALID_INPUT, "nfseDps.buildId", "nfseDps.R3", "nfseDps.buildId: " + message);
  }
}
