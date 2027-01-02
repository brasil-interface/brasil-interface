package br.com.brasilinterface;

import java.util.List;
import java.util.Optional;
import java.util.regex.Pattern;
import org.jspecify.annotations.Nullable;

/** Brazilian phone numbers under the Anatel plan (phone.R1 to phone.R19). */
public final class Phone {
  // Separators (C-NORM-3): parentheses, hyphen and space. `+` is never a separator (phone.R2).
  private static final Normalise.Shape SHAPE =
      new Normalise.Shape(
          "()- ",
          false,
          Pattern.compile("[0-9]{10,11}"),
          "phone.R1",
          new Normalise.Steps("phone.R2", "phone.R1", "phone.R1", Normalise.DIGIT));
  private static final String FIXED_MASK = "dd dddd-dddd";
  private static final String MOBILE_MASK = "dd ddddd-dddd";
  // The kinds of subscriber the code names (phone.R17). The third one is scm.
  private static final String LANDLINE = "landline";
  private static final String MOBILE = "mobile";
  private static final List<String[]> SUBSCRIBERS = Rows.of(Data.PHONE_SUBSCRIBERS);
  private static final List<String> DDDS = List.copyOf(Data.PHONE_AREA_CODES.keySet());

  /** The series of CNG service numbers (phone.R15). */
  private static final List<String> SERVICE_SERIES = List.of("300", "303", "500", "800", "900");

  private Phone() {}

  /** Options for {@link #isValid(String, IsValidOptions)}. */
  public static final class IsValidOptions {
    private final Optional<String> asOf;

    private IsValidOptions(Optional<String> asOf) {
      this.asOf = asOf;
    }

    /** A builder with every option at its default. */
    public static Builder builder() {
      return new Builder();
    }

    /** Builds a {@link IsValidOptions}. */
    public static final class Builder {
      private Optional<String> asOf = Optional.empty();

      private Builder() {}

      /**
       * An ISO date: only the prefixes that hold on that day count (phone.R19). Without it, a
       * number counts if it is valid before or after 1 March 2027.
       */
      public Builder asOf(@Nullable String value) {
        this.asOf = Optional.ofNullable(value);
        return this;
      }

      /** Builds the options. */
      public IsValidOptions build() {
        return new IsValidOptions(asOf);
      }
    }
  }

  /** Options for {@link #isValidLandline(String, IsValidLandlineOptions)}. */
  public static final class IsValidLandlineOptions {
    private final Optional<String> asOf;

    private IsValidLandlineOptions(Optional<String> asOf) {
      this.asOf = asOf;
    }

    /** A builder with every option at its default. */
    public static Builder builder() {
      return new Builder();
    }

    /** Builds a {@link IsValidLandlineOptions}. */
    public static final class Builder {
      private Optional<String> asOf = Optional.empty();

      private Builder() {}

      /**
       * An ISO date: only the prefixes that hold on that day count (phone.R19). Without it, a
       * number counts if it is valid before or after 1 March 2027.
       */
      public Builder asOf(@Nullable String value) {
        this.asOf = Optional.ofNullable(value);
        return this;
      }

      /** Builds the options. */
      public IsValidLandlineOptions build() {
        return new IsValidLandlineOptions(asOf);
      }
    }
  }

  /** Options for {@link #isValidMobile(String, IsValidMobileOptions)}. */
  public static final class IsValidMobileOptions {
    private final Optional<String> asOf;

    private IsValidMobileOptions(Optional<String> asOf) {
      this.asOf = asOf;
    }

    /** A builder with every option at its default. */
    public static Builder builder() {
      return new Builder();
    }

    /** Builds a {@link IsValidMobileOptions}. */
    public static final class Builder {
      private Optional<String> asOf = Optional.empty();

      private Builder() {}

      /**
       * An ISO date: only the prefixes that hold on that day count (phone.R19). Without it, a
       * number counts if it is valid before or after 1 March 2027.
       */
      public Builder asOf(@Nullable String value) {
        this.asOf = Optional.ofNullable(value);
        return this;
      }

      /** Builds the options. */
      public IsValidMobileOptions build() {
        return new IsValidMobileOptions(asOf);
      }
    }
  }

  /** Options for {@link #generate(GenerateOptions)}. */
  public static final class GenerateOptions {
    private final boolean formatted;

    private GenerateOptions(boolean formatted) {
      this.formatted = formatted;
    }

    /** A builder with every option at its default. */
    public static Builder builder() {
      return new Builder();
    }

    /** Builds a {@link GenerateOptions}. Every option defaults as documented on its setter. */
    public static final class Builder {
      private boolean formatted;

      private Builder() {}

      /** Returns {@code DD 9NNNN-NNNN} instead of 11 digits. Default false. */
      public Builder formatted(boolean value) {
        this.formatted = value;
        return this;
      }

      /** Builds the options. */
      public GenerateOptions build() {
        return new GenerateOptions(formatted);
      }
    }
  }

  /**
   * Whether the value is a valid phone number: a DDD from the table and a subscriber number that is
   * valid before or after 1 March 2027 (phone.R1 to phone.R6, R8, R17). Never throws for a bad
   * value.
   */
  public static boolean isValid(@Nullable String value) {
    return validKind(value, Optional.empty()).isPresent();
  }

  /**
   * As {@link #isValid(String)}, on the day {@code asOf} (phone.R19). Throws {@code
   * INVALID_ARGUMENT} when {@code asOf} is not an ISO date.
   */
  public static boolean isValid(@Nullable String value, @Nullable IsValidOptions options) {
    Optional<String> asOf = options == null ? Optional.empty() : options.asOf;
    checkAsOf("phone.isValid", asOf);
    return validKind(value, asOf).isPresent();
  }

  /** Whether the value is a valid fixed number (phone.R13). */
  public static boolean isValidLandline(@Nullable String value) {
    return validKind(value, Optional.empty()).filter(LANDLINE::equals).isPresent();
  }

  /**
   * As {@link #isValidLandline(String)}, on the day {@code asOf} (phone.R19). Throws {@code
   * INVALID_ARGUMENT} when {@code asOf} is not an ISO date.
   */
  public static boolean isValidLandline(
      @Nullable String value, @Nullable IsValidLandlineOptions options) {
    Optional<String> asOf = options == null ? Optional.empty() : options.asOf;
    checkAsOf("phone.isValidLandline", asOf);
    return validKind(value, asOf).filter(LANDLINE::equals).isPresent();
  }

  /** Whether the value is a valid mobile number (phone.R14). */
  public static boolean isValidMobile(@Nullable String value) {
    return validKind(value, Optional.empty()).filter(MOBILE::equals).isPresent();
  }

  /**
   * As {@link #isValidMobile(String)}, on the day {@code asOf} (phone.R19). Throws {@code
   * INVALID_ARGUMENT} when {@code asOf} is not an ISO date.
   */
  public static boolean isValidMobile(
      @Nullable String value, @Nullable IsValidMobileOptions options) {
    Optional<String> asOf = options == null ? Optional.empty() : options.asOf;
    checkAsOf("phone.isValidMobile", asOf);
    return validKind(value, asOf).filter(MOBILE::equals).isPresent();
  }

  /**
   * Whether the value is a CNG service number: 10 digits after trim and separators, in series 300,
   * 303, 500, 800 or 900 (phone.R15). No DDD check; a 3-digit utility code is not one (phone.R16).
   */
  public static boolean isValidService(@Nullable String value) {
    return Normalise.canonical(value, SHAPE)
        .filter(s -> s.length() == 10 && SERVICE_SERIES.contains(s.substring(0, 3)))
        .isPresent();
  }

  /**
   * Formats as {@code DD NNNN-NNNN} (fixed) or {@code DD NNNNN-NNNN} (9 digits). Checks the shape
   * and the subscriber rule only, not the DDD (phone.R10).
   */
  public static String format(@Nullable String value) {
    String s = shapeOk("phone.format", value);
    return Digits.mask(s.length() == 10 ? FIXED_MASK : MOBILE_MASK, s);
  }

  /**
   * The canonical form (digits only, DDD and subscriber) of a value that passes the shape and
   * subscriber checks of {@link #format}, without the DDD check (phone.R11).
   */
  public static String parse(@Nullable String value) {
    return shapeOk("phone.parse", value);
  }

  /**
   * Removes a leading {@code +55} and the blanks after it (phone.R9). Any other value comes back
   * trimmed and unchanged. Throws {@code INVALID_INPUT} for an empty value, or one with nothing
   * after {@code +55}.
   */
  public static String removeInternationalDialingCode(@Nullable String value) {
    String fn = "phone.removeInternationalDialingCode";
    String t =
        Normalise.bounded(value)
            .filter(s -> !s.isEmpty())
            .orElseThrow(() -> r9(fn, "value is empty"));
    if (!t.startsWith("+55")) {
      return t;
    }
    String rest = Normalise.trim(t.substring(3));
    if (rest.isEmpty()) {
      throw r9(fn, "nothing after +55");
    }
    return rest;
  }

  /** A random mobile number: a DDD from the table and a subscriber starting with 9 (phone.R12). */
  public static String generate() {
    return generate(GenerateOptions.builder().build());
  }

  /**
   * A random mobile number, masked when {@code formatted} is set (phone.R12). Test data only: a
   * generated number can belong to a real person.
   */
  public static String generate(@Nullable GenerateOptions options) {
    boolean formatted = options != null && options.formatted;
    String s = DDDS.get(Digits.randomIndex(DDDS.size())) + "9" + Digits.random(8, Digits.DIGITS);
    return formatted ? Digits.mask(MOBILE_MASK, s) : s;
  }

  /** Throws when {@code asOf} is not an ISO date (C-OPT-2). */
  private static void checkAsOf(String fn, Optional<String> asOf) {
    if (asOf.isPresent() && IsoDate.parseDay(asOf.get()).isEmpty()) {
      throw BrasilInterfaceException.badArgument(
          fn, "asOf", "C-OPT-2", fn + ": asOf is not an ISO date");
    }
  }

  /** The kind of subscriber of a valid number: a DDD from the table and a prefix that holds. */
  private static Optional<String> validKind(@Nullable String value, Optional<String> date) {
    return Normalise.canonical(value, SHAPE)
        .filter(s -> Data.PHONE_AREA_CODES.containsKey(s.substring(0, 2)))
        .flatMap(s -> kindOf(s, date));
  }

  /** The canonical form of a value that passes the shape and the subscriber rule (R4, R5, R18). */
  private static String shapeOk(String fn, @Nullable String value) {
    String s = Normalise.require(fn, value, SHAPE);
    if (kindOf(s, Optional.empty()).isEmpty()) {
      String rule = s.length() == 11 ? "phone.R4" : "phone.R5";
      throw new BrasilInterfaceException(
          ErrorKind.INVALID_INPUT, fn, rule, fn + ": subscriber shape is wrong");
    }
    return s;
  }

  /**
   * The kind of subscriber of a canonical number, empty when no prefix fits (phone.R4, R5, R18).
   * Only the prefixes that hold on {@code date} count, or every prefix without one (phone.R17).
   */
  private static Optional<String> kindOf(String s, Optional<String> date) {
    return SUBSCRIBERS.stream()
        .filter(row -> LANDLINE.equals(row[0]) == (s.length() == 10) && s.startsWith(row[1], 2))
        .filter(row -> date.isEmpty() || holds(row, date.get()))
        .map(row -> row[0])
        .findFirst();
  }

  /** Whether a row of the table is in force on a day. An absent date is an empty cell. */
  private static boolean holds(String[] row, String day) {
    return row[2].compareTo(day) <= 0 && (row[3].isEmpty() || day.compareTo(row[3]) <= 0);
  }

  private static BrasilInterfaceException r9(String fn, String detail) {
    return new BrasilInterfaceException(
        ErrorKind.INVALID_INPUT, fn, "phone.R9", fn + ": " + detail);
  }
}
