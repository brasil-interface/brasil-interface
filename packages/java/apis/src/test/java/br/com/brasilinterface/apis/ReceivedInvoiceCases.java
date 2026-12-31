package br.com.brasilinterface.apis;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.PrintWriter;
import java.io.StringWriter;
import java.io.UncheckedIOException;
import java.lang.reflect.RecordComponent;
import java.math.BigInteger;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.interfaces.ECPrivateKey;
import java.time.Duration;
import java.util.ArrayList;
import java.util.Base64;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.regex.Pattern;
import java.util.stream.Collectors;
import java.util.stream.Stream;
import java.util.zip.GZIPOutputStream;
import org.jspecify.annotations.Nullable;
import org.junit.jupiter.api.function.Executable;

/**
 * The cases every language shares. How to read them is in {@code about}, at the top of
 * spec/domains/receivedInvoice/cases.json.
 */
final class ReceivedInvoiceCases {
  /**
   * What Java can pass. The other needs are a value of a wrong type, an unknown name, and a TLS
   * that refuses RSA with 1024 bits: the one of the JDK takes it.
   */
  private static final Set<String> CAN = Set.of("nullRequest", "nullField", "checksVersion");

  static final Map<?, ?> ALL = load();
  static final Issued ROOT = Issued.root("Invented Company Root CA");
  static final Issued MIDDLE = ROOT.authority("Invented Company CA");
  static final Issued COMPANY =
      MIDDLE.company("EMPRESA INVENTADA:12ABC34501DE35", Issued.keysOf("EC", 256));
  private static final Issued WEAK =
      MIDDLE.company("EMPRESA FRACA INVENTADA", Issued.keysOf("RSA", 1024));
  static final Issued SERVER_ROOT = Issued.root("Invented Server CA");
  static final Issued SERVER = SERVER_ROOT.server(127, 0, 0, 1);
  private static final Issued STRANGER =
      MIDDLE.company("OUTRA EMPRESA INVENTADA", Issued.keysOf("EC", 256));
  private static final Map<String, String> PEMS = pems();

  /** What no error may show, with a line of each key and certificate. */
  static final List<String> HIDDEN =
      Stream.concat(
              list(ALL.get("secrets")).stream().map(String::valueOf),
              Stream.of("companyKey", "strangerKey", "company")
                  .map(name -> string(PEMS, name).lines().toList().get(1)))
          .toList();

  private ReceivedInvoiceCases() {}

  private static Map<?, ?> load() {
    for (Path dir = Path.of("").toAbsolutePath(); dir != null; dir = dir.getParent()) {
      Path file = dir.resolve("spec/domains/receivedInvoice/cases.json");
      if (Files.isRegularFile(file)) {
        try {
          return map(withNulls(Json.parseOrNone(Files.readString(file))));
        } catch (IOException e) {
          throw new UncheckedIOException(e);
        }
      }
    }
    throw new IllegalStateException("no cases.json");
  }

  /** The value with a null for each JSON null, which {@link Json} does not give. */
  private static @Nullable Object withNulls(Object value) {
    if (value instanceof List<?> all) {
      List<@Nullable Object> out = new ArrayList<>();
      all.forEach(each -> out.add(withNulls(each)));
      return out;
    }
    if (value instanceof Map<?, ?> all) {
      Map<Object, @Nullable Object> out = new HashMap<>();
      all.forEach((name, each) -> out.put(name, withNulls(each)));
      return out;
    }
    return value == Json.NONE ? null : value;
  }

  private static Map<String, String> pems() {
    Map<String, String> out = new HashMap<>();
    map(ALL.get("pemTexts")).forEach((name, text) -> out.put(name.toString(), text.toString()));
    out.put("root", ROOT.certificatePem());
    out.put("middle", MIDDLE.certificatePem());
    out.put("brokenMiddle", MIDDLE.certificatePem().replaceFirst("\n.{20}", "\nAAAA"));
    out.put("company", COMPANY.certificatePem());
    out.put("serverRoot", SERVER_ROOT.certificatePem());
    out.put("companyKey", COMPANY.keyPem());
    out.put("companyKeyEncrypted", COMPANY.encryptedKeyPem());
    out.put("strangerKey", STRANGER.keyPem());
    out.put("damaged", COMPANY.damagedPem("(?<=^.{8})30", "31"));
    out.put("badVersion", COMPANY.damagedPem("a003020102", "a003020109"));
    // The last byte of the private value, xor 1.
    BigInteger own = ((ECPrivateKey) COMPANY.keys().getPrivate()).getS();
    out.put("damagedKey", COMPANY.damagedKeyPem(hex(own), hex(own.flipBit(0))));
    out.put("badCurveKey", COMPANY.damagedKeyPem("2a8648ce3d030107", "2a8648ce3d030109"));
    out.put("weak", WEAK.certificatePem());
    out.put("weakKey", WEAK.keyPem());
    out.put(
        "rsaKey", Issued.pem("PRIVATE KEY", Issued.keysOf("RSA", 2048).getPrivate().getEncoded()));
    return out;
  }

  /** A private value of P-256, in its 32 bytes. */
  private static String hex(BigInteger value) {
    return String.format("0420%064x", value);
  }

  static Map<?, ?> map(@Nullable Object value) {
    return value == null ? Map.of() : (Map<?, ?>) value;
  }

  static List<?> list(@Nullable Object value) {
    return value == null ? List.of() : (List<?>) value;
  }

  /** The text at a name that must be there. */
  static String string(Map<?, ?> from, String name) {
    return Objects.requireNonNull(from.get(name), name).toString();
  }

  /** The cases of a list that Java can run. */
  static List<Map<?, ?>> of(String name) {
    List<Map<?, ?>> found = new ArrayList<>();
    for (Object each : list(ALL.get(name))) {
      if (CAN.containsAll(list(map(each).get("needs")))) {
        found.add(map(each));
      }
    }
    return found;
  }

  /** A value of a case, with the PEM in the place of its names. */
  private static @Nullable String text(@Nullable Object value) {
    if (value instanceof Map<?, ?> named) {
      return list(named.get("pem")).stream().map(PEMS::get).collect(Collectors.joining());
    }
    return (String) value;
  }

  private static Map<Object, Object> merged(@Nullable Object... maps) {
    Map<Object, Object> out = new HashMap<>();
    for (Object each : maps) {
      out.putAll(map(each));
    }
    return out;
  }

  private static <B extends ReceivedInvoiceRequest.Builder<B>> B filled(
      B builder, Map<Object, Object> fields) {
    Object environment = fields.remove("environment");
    // An enum cannot hold a bad one: it is left out, as `needs` says.
    builder.environment(
        "test".equals(environment)
            ? ReceivedInvoice.Environment.TEST
            : environment == null ? null : ReceivedInvoice.Environment.PRODUCTION);
    return builder
        .certificatePem(text(fields.remove("certificatePem")))
        .privateKeyPem(text(fields.remove("privateKeyPem")))
        .taxId(text(fields.remove("taxId")))
        .stateCode(text(fields.remove("stateCode")));
  }

  /** The good request of a function with the change, or null for a null change. */
  static @Nullable ReceivedInvoiceRequest requestOf(String fn, @Nullable Object change) {
    if (change == null) {
      return null;
    }
    Map<?, ?> base = map(ALL.get("base"));
    Map<Object, Object> fields = merged(base.get("request"), base.get(fn), change);
    ReceivedInvoiceRequest request =
        switch (fn) {
          case "listSince" ->
              filled(ListSinceRequest.builder(), fields)
                  .afterNsu(text(fields.remove("afterNsu")))
                  .build();
          case "getByNsu" ->
              filled(GetByNsuRequest.builder(), fields).nsu(text(fields.remove("nsu"))).build();
          default ->
              filled(GetByKeyRequest.builder(), fields).key(text(fields.remove("key"))).build();
        };
    assertEquals(Map.of(), fields, "every field was used");
    return request;
  }

  /** The options of a case. With a base URL, for the fake server there. */
  static ReceivedInvoiceOptions.Builder optionsOf(
      @Nullable String baseUrl, @Nullable Object change) {
    Map<Object, Object> fields =
        baseUrl == null
            ? merged(change)
            : merged(Map.of("baseUrl", baseUrl), map(ALL.get("base")).get("options"), change);
    ReceivedInvoiceOptions.Builder builder =
        ReceivedInvoiceOptions.builder()
            .baseUrl(text(fields.remove("baseUrl")))
            .serverCaPem(text(fields.remove("serverCaPem")));
    if (fields.remove("timeout") instanceof Double seconds) {
      builder.timeout(Duration.ofSeconds(seconds.longValue()));
    }
    assertEquals(Map.of(), fields, "every option was used");
    return builder;
  }

  static @Nullable Object call(
      String fn, @Nullable ReceivedInvoiceRequest request, ReceivedInvoiceOptions options) {
    return switch (fn) {
      case "listSince" -> ReceivedInvoice.listSince((ListSinceRequest) request, options);
      case "getByNsu" -> ReceivedInvoice.getByNsu((GetByNsuRequest) request, options);
      default -> ReceivedInvoice.getByKey((GetByKeyRequest) request, options);
    };
  }

  /** The text of a reply or a document. */
  static String textOf(Map<?, ?> recipe) {
    String name = string(recipe, "text");
    Map<?, ?> known = map(ALL.get("texts"));
    String text = known.containsKey(name) ? string(known, name) : name;
    for (Object pair : list(recipe.get("replace"))) {
      String from = (String) list(pair).get(0);
      int at = text.indexOf(from);
      assertTrue(at >= 0, () -> "there is no " + from);
      text = text.substring(0, at) + list(pair).get(1) + text.substring(at + from.length());
    }
    if (recipe.get("fill") instanceof List<?> fill && fill.get(2) instanceof Double times) {
      String many = fill.get(1).toString().repeat(times.intValue());
      text = text.replaceFirst(Pattern.quote(fill.get(0).toString()), many);
    }
    int size = recipe.get("padTo") instanceof Double to ? to.intValue() : 0;
    int missing = size - text.getBytes(StandardCharsets.UTF_8).length;
    return text + " ".repeat(Math.max(0, missing));
  }

  static byte[] gzip(byte[] text) {
    ByteArrayOutputStream out = new ByteArrayOutputStream();
    try (GZIPOutputStream gzip = new GZIPOutputStream(out)) {
      gzip.write(text);
    } catch (IOException e) {
      throw new UncheckedIOException(e);
    }
    return out.toByteArray();
  }

  private static String zipped(Map<?, ?> document) {
    StringBuilder out = new StringBuilder("<docZip");
    Map.of("NSU", "000000000000007", "schema", "x_v1.01.xsd")
        .forEach(
            (name, usual) -> {
              String key = name.toLowerCase(Locale.ROOT);
              Object value = document.containsKey(key) ? document.get(key) : usual;
              if (value != null) {
                out.append(" " + name + "=\"" + value + "\"");
              }
            });
    Object content = document.get("content");
    return out.append('>')
        .append(
            content == null
                ? Base64.getEncoder()
                    .encodeToString(gzip(textOf(document).getBytes(StandardCharsets.UTF_8)))
                : content)
        .append("</docZip>")
        .toString();
  }

  /** Makes the fake server give the reply of a case. */
  static void serve(ReceivedInvoiceServer server, Map<?, ?> recipe) {
    String documents =
        list(recipe.get("documents")).stream()
            .map(each -> zipped(map(each)))
            .collect(Collectors.joining());
    Map<String, String> headers = new HashMap<>();
    map(recipe.get("headers")).forEach((name, value) -> headers.put("" + name, "" + value));
    server.serve(
        recipe.get("status") instanceof Double status ? status.intValue() : 200,
        headers,
        textOf(recipe).replace("{documents}", documents));
  }

  /** What a call must give, with the text of each document in the place of {@code sent}. */
  static @Nullable Object returnsOf(@Nullable Object expected, Map<?, ?> recipe) {
    if (expected == null) {
      return null;
    }
    List<?> sent = list(recipe.get("documents"));
    Map<Object, Object> out = merged(expected);
    if (out.get("documents") instanceof List<?> documents) {
      List<Object> filled = new ArrayList<>();
      for (int i = 0; i < documents.size(); i++) {
        filled.add(withText(map(documents.get(i)), recipeAt(sent, i)));
      }
      out.put("documents", filled);
      return out;
    }
    return withText(out, recipeAt(sent, 0));
  }

  /** The recipe of a document, or none for one that the text of the reply has. */
  private static Map<?, ?> recipeAt(List<?> sent, int at) {
    return at < sent.size() ? map(sent.get(at)) : Map.of();
  }

  private static Object withText(Map<?, ?> document, Map<?, ?> recipe) {
    return "sent".equals(document.get("xml"))
        ? merged(document, Map.of("xml", textOf(recipe)))
        : document;
  }

  /** A result as the cases write it. */
  static @Nullable Object asSpec(@Nullable Object value) {
    if (value instanceof Optional<?> optional) {
      return asSpec(optional.orElse(null));
    }
    if (value instanceof List<?> all) {
      return all.stream().map(ReceivedInvoiceCases::asSpec).toList();
    }
    if (value instanceof Enum<?> constant) {
      String[] words = constant.name().toLowerCase(Locale.ROOT).split("_", -1);
      return words.length == 1
          ? words[0]
          : words[0] + Character.toUpperCase(words[1].charAt(0)) + words[1].substring(1);
    }
    if (!(value instanceof Record)) {
      return value;
    }
    Map<String, Object> out = new HashMap<>();
    for (RecordComponent each : value.getClass().getRecordComponents()) {
      try {
        out.put(each.getName(), asSpec(each.getAccessor().invoke(value)));
      } catch (ReflectiveOperationException e) {
        throw new IllegalStateException(e);
      }
    }
    return out;
  }

  /** The error of a call, which shows nothing secret, not in its causes either (R10). */
  static BrasilInterfaceApiException refused(Executable run) {
    BrasilInterfaceApiException error = assertThrows(BrasilInterfaceApiException.class, run);
    StringWriter shown = new StringWriter();
    error.printStackTrace(new PrintWriter(shown, true));
    shown.write(error + " " + error.getField() + error.getRule() + error.getFunction());
    assertEquals(List.of(), HIDDEN.stream().filter(shown.toString()::contains).toList());
    return error;
  }

  /** Compares an error with the one of a case. An error with no rule there may have any. */
  static void check(BrasilInterfaceApiException error, Map<?, ?> expected) {
    assertEquals(expected.get("kind"), error.getKind().name().toLowerCase(Locale.ROOT));
    if (expected.containsKey("rule")) {
      assertEquals(expected.get("rule"), error.getRule());
    }
    assertEquals(expected.get("field"), error.getField().orElse(null));
    Double wait = error.getRetryAfter().map(each -> (double) each.toSeconds()).orElse(null);
    assertEquals(expected.get("retryAfter"), wait);
    String message = Objects.requireNonNull(error.getMessage());
    for (Object says : list(expected.get("says"))) {
      assertTrue(message.contains(says.toString()), message);
    }
    for (Object saysNot : list(expected.get("saysNot"))) {
      assertTrue(!message.contains(saysNot.toString()), message);
    }
  }
}
