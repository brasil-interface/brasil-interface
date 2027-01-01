package br.com.brasilinterface;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeMap;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.jspecify.annotations.Nullable;

/**
 * Offline pre-submission structural checker for unsigned pipe-delimited SPED EFD-ICMS/IPI text
 * files (sped.R1 to R7).
 */
public final class Sped {
  private static final String FN = "sped.checkStructure";
  private static final Pattern REG_RE = Pattern.compile("^[0-9A-Z]{4}$");
  private static final Pattern DIGITS_RE = Pattern.compile("^[0-9]+$");
  private static final Pattern DATE8_RE = Pattern.compile("^([0-9]{2})([0-9]{2})([0-9]{4})$");

  private Sped() {}

  /** One structural issue found in an unsigned SPED EFD-ICMS/IPI file. */
  public record SpedIssue(int line, String register, String code, String message) {}

  /** Result of {@link #checkStructure(String)}. */
  public record SpedCheckResult(boolean valid, int lineCount, List<SpedIssue> issues) {}

  private record ParsedLine(int lineNo, String register, List<String> fields) {}

  /**
   * Checks the envelope structure, block closers ({@code x990}), register counts ({@code 9900}),
   * and opening dates ({@code 0000}) of an unsigned pipe-delimited SPED EFD-ICMS/IPI file (before
   * digital signing). Throws {@link BrasilInterfaceException} with {@code INVALID_INPUT} for null
   * or blank input (sped.R1).
   */
  public static SpedCheckResult checkStructure(@Nullable String value) {
    if (value == null || Normalise.trim(value).isEmpty()) {
      throw new BrasilInterfaceException(
          ErrorKind.INVALID_INPUT, FN, "sped.R1", "SPED content must be a non-empty string");
    }

    String normalized = value.replace("\r\n", "\n");
    String body =
        normalized.endsWith("\n") ? normalized.substring(0, normalized.length() - 1) : normalized;
    String[] lines = body.split("\n", -1);
    int lineCount = lines.length;

    List<SpedIssue> issues = new ArrayList<>();
    Map<String, Integer> counts = new TreeMap<>();
    Map<Character, Integer> blockCounts = new HashMap<>();
    List<ParsedLine> parsed = new ArrayList<>(lineCount);

    for (int i = 0; i < lineCount; i++) {
      String raw = lines[i];
      int lineNo = i + 1;
      if (!raw.startsWith("|") || !raw.endsWith("|") || raw.length() < 2) {
        issues.add(new SpedIssue(lineNo, "", "bad_framing", "line must start and end with '|'"));
        continue;
      }
      List<String> fields = Arrays.asList(raw.substring(1, raw.length() - 1).split("\\|", -1));
      String reg = fields.get(0);
      if (!REG_RE.matcher(reg).matches()) {
        issues.add(new SpedIssue(lineNo, reg, "bad_register", "invalid register code: " + reg));
        continue;
      }
      counts.merge(reg, 1, Integer::sum);
      blockCounts.merge(reg.charAt(0), 1, Integer::sum);
      parsed.add(new ParsedLine(lineNo, reg, fields));
    }

    ParsedLine first = parsed.isEmpty() ? null : parsed.get(0);
    if (first == null || first.lineNo() != 1 || !"0000".equals(first.register())) {
      issues.add(
          new SpedIssue(
              1,
              first == null ? "" : first.register(),
              "missing_opening",
              "first line must be register 0000"));
    }

    ParsedLine last = parsed.isEmpty() ? null : parsed.get(parsed.size() - 1);
    if (last == null || last.lineNo() != lineCount || !"9999".equals(last.register())) {
      issues.add(
          new SpedIssue(
              lineCount,
              last == null ? "" : last.register(),
              "missing_closing",
              "last line must be register 9999"));
    }

    Set<String> seen9900 = new HashSet<>();
    boolean has9900 = counts.getOrDefault("9900", 0) > 0;

    for (ParsedLine row : parsed) {
      String reg = row.register();
      if ("0000".equals(reg)) {
        checkDateRange(row, issues);
      } else if ("9900".equals(reg)) {
        checkRegisterCount(row, counts, seen9900, issues);
      } else if (reg.endsWith("990")) {
        checkBlockCount(row, blockCounts, issues);
      } else if ("9999".equals(reg)) {
        checkLineCount(row, lineCount, issues);
      }
    }

    if (has9900) {
      for (String reg : counts.keySet()) {
        if (!seen9900.contains(reg)) {
          issues.add(
              new SpedIssue(
                  0, reg, "missing_register_count", "missing 9900 count for register " + reg));
        }
      }
    }

    return new SpedCheckResult(issues.isEmpty(), lineCount, List.copyOf(issues));
  }

  private static void checkDateRange(ParsedLine row, List<SpedIssue> issues) {
    Matcher iniMatcher = DATE8_RE.matcher(field(row.fields(), 3));
    Matcher finMatcher = DATE8_RE.matcher(field(row.fields(), 4));
    if (!iniMatcher.matches() || !finMatcher.matches()) {
      return;
    }
    int ini = toDateKey(iniMatcher);
    int fin = toDateKey(finMatcher);
    if (ini < 0 || fin < 0) {
      issues.add(
          new SpedIssue(
              row.lineNo(), "0000", "invalid_date_range", "invalid DT_INI or DT_FIN date"));
    } else if (ini > fin) {
      issues.add(
          new SpedIssue(row.lineNo(), "0000", "invalid_date_range", "DT_INI is after DT_FIN"));
    }
  }

  private static void checkRegisterCount(
      ParsedLine row, Map<String, Integer> counts, Set<String> seen9900, List<SpedIssue> issues) {
    String target = field(row.fields(), 1);
    String declaredRaw = field(row.fields(), 2);
    if (!seen9900.add(target)) {
      issues.add(
          new SpedIssue(
              row.lineNo(),
              "9900",
              "duplicate_register_count",
              "duplicate 9900 count for register " + target));
    }
    int actual = counts.getOrDefault(target, 0);
    int declared = parseCount(declaredRaw);
    if (declared != actual) {
      issues.add(
          new SpedIssue(
              row.lineNo(),
              "9900",
              "register_count_mismatch",
              "register "
                  + target
                  + " count mismatch: declared "
                  + declaredRaw
                  + ", actual "
                  + actual));
    }
  }

  private static void checkBlockCount(
      ParsedLine row, Map<Character, Integer> blockCounts, List<SpedIssue> issues) {
    char blk = row.register().charAt(0);
    int actual = blockCounts.getOrDefault(blk, 0);
    String declaredRaw = field(row.fields(), 1);
    int declared = parseCount(declaredRaw);
    if (declared != actual) {
      String code =
          "9990".equals(row.register()) ? "block9_count_mismatch" : "block_count_mismatch";
      issues.add(
          new SpedIssue(
              row.lineNo(),
              row.register(),
              code,
              "block " + blk + " count mismatch: declared " + declaredRaw + ", actual " + actual));
    }
  }

  private static void checkLineCount(ParsedLine row, int lineCount, List<SpedIssue> issues) {
    String declaredRaw = field(row.fields(), 1);
    int declared = parseCount(declaredRaw);
    if (declared != lineCount) {
      issues.add(
          new SpedIssue(
              row.lineNo(),
              "9999",
              "line_count_mismatch",
              "line count mismatch: declared " + declaredRaw + ", actual " + lineCount));
    }
  }

  private static String field(List<String> fields, int index) {
    return index < fields.size() ? fields.get(index) : "";
  }

  private static int parseCount(String raw) {
    if (!DIGITS_RE.matcher(raw).matches()) {
      return -1;
    }
    try {
      return Integer.parseInt(raw);
    } catch (NumberFormatException e) {
      return -1;
    }
  }

  private static int toDateKey(Matcher m) {
    int d = Integer.parseInt(m.group(1));
    int mo = Integer.parseInt(m.group(2));
    int y = Integer.parseInt(m.group(3));
    if (y < 1 || mo < 1 || mo > 12 || d < 1 || d > daysInMonth(y, mo)) {
      return -1;
    }
    return y * 10000 + mo * 100 + d;
  }

  private static int daysInMonth(int y, int m) {
    if (m == 2) {
      return isLeap(y) ? 29 : 28;
    }
    return m == 4 || m == 6 || m == 9 || m == 11 ? 30 : 31;
  }

  private static boolean isLeap(int y) {
    return (y % 4 == 0 && y % 100 != 0) || y % 400 == 0;
  }
}
