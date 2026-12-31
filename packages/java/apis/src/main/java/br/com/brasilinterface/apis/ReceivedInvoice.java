package br.com.brasilinterface.apis;

import static br.com.brasilinterface.apis.ReceivedInvoiceDocument.NFE;
import static br.com.brasilinterface.apis.ReceivedInvoiceDocument.textAt;

import java.net.http.HttpClient;
import java.security.PrivateKey;
import java.security.cert.X509Certificate;
import java.time.Duration;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.function.Supplier;
import java.util.regex.Pattern;
import java.util.stream.Stream;
import javax.net.ssl.SSLContext;
import org.jspecify.annotations.Nullable;
import org.w3c.dom.Element;

/**
 * The invoices (NF-e) and events the tax authority keeps for a company (spec domain {@code
 * receivedInvoice}). They come from {@code NFeDistribuicaoDFe}, which needs the company's own
 * ICP-Brasil certificate.
 */
public final class ReceivedInvoice {
  private static final String PATH = "/NFeDistribuicaoDFe/NFeDistribuicaoDFe.asmx";
  private static final Pattern FAKE_SERVER =
      Pattern.compile("https://127\\.0\\.0\\.1:[1-9][0-9]{0,4}/");
  private static final String SOAP = "http://schemas.xmlsoap.org/soap/envelope/";
  private static final String WSDL = "http://www.portalfiscal.inf.br/nfe/wsdl/NFeDistribuicaoDFe";
  private static final Map<String, String> HEADERS =
      Map.of(
          "accept", "text/xml",
          "content-type", "text/xml; charset=utf-8",
          // SOAP 1.1, section 6.1.1, wants this header.
          "soapaction", '"' + WSDL + "/nfeDistDFeInteresse\"");
  private static final Pattern STATE = Pattern.compile("1[1-7]|2[1-9]|3[1235]|4[123]|5[0123]");
  private static final Pattern NSU = Pattern.compile("[0-9]{1,15}");
  private static final Pattern DIGITS = Pattern.compile("[0-9]++");
  private static final Pattern STATUS = Pattern.compile("[0-9]{3}");
  // The lookbehind starts a trailing run at its first space only, as in Text: a long run inside the
  // text would take quadratic time.
  private static final Pattern OUTER_SPACES =
      Pattern.compile("^[ \t\r\n]++|(?<![ \t\r\n])[ \t\r\n]++\\z");
  private static final Pattern ZEROS = Pattern.compile("^0+");
  private static final int MAX_REPLY = 16 * Http.MEBIBYTE; // receivedInvoice.R4
  private static final int MAX_TAGS = 1000; // of a reply (receivedInvoice.R5)
  private static final int PAGE_SIZE = 50;
  private static final Pattern AUTH = Pattern.compile("28[0-6]|47[23]|593");
  private static final Pattern BAD_KEY = Pattern.compile("236|61[4-9]|632|64[01]|65[34]");

  private ReceivedInvoice() {}

  /** The service to ask. */
  public enum Environment {
    /** The real one. */
    PRODUCTION("https://www1.nfe.fazenda.gov.br", "1"),
    /** The one for tests, {@code homologação}. */
    TEST("https://hom1.nfe.fazenda.gov.br", "2");

    final String address;
    final String code;

    Environment(String address, String code) {
      this.address = address;
      this.code = code;
    }
  }

  /** What a document is, by its root element (receivedInvoice.R8). */
  public enum DocumentType {
    /** A whole invoice, {@code nfeProc}. */
    INVOICE,
    /** {@code resNFe}. */
    INVOICE_SUMMARY,
    /** A whole event, {@code procEventoNFe}. */
    EVENT,
    /** {@code resEvento}. */
    EVENT_SUMMARY,
    /** Any other. */
    OTHER,
    /** One that could not be read. Its NSU still counts. */
    UNREADABLE
  }

  /** What the tax authority made of an invoice. */
  public enum InvoiceStatus {
    AUTHORIZED,
    DENIED,
    CANCELLED
  }

  /**
   * The main fields of an invoice, as sent.
   *
   * @param issuerTaxId the CNPJ or CPF of the issuer
   * @param issuerName the name of the issuer
   * @param issuedAt when it was issued
   * @param total the total value
   * @param status empty when the document does not say one of the three
   */
  public record InvoiceSummary(
      String issuerTaxId,
      String issuerName,
      String issuedAt,
      String total,
      Optional<InvoiceStatus> status) {}

  /**
   * The main fields of an event, as sent.
   *
   * @param code the code of the event
   * @param sequence its number among the events of this code
   * @param description its name
   * @param occurredAt when it happened
   * @param protocol the protocol of the event
   */
  public record EventSummary(
      String code, String sequence, String description, String occurredAt, String protocol) {}

  /**
   * One document. Its XML signature is not checked (receivedInvoice.R9).
   *
   * @param nsu its number, or empty when absent
   * @param schema the schema the service names, for example {@code resNFe_v1.01.xsd}
   * @param type what it is
   * @param xml the text as sent, to store; empty for bad base64, gzip or UTF-8, or over 1 MiB
   * @param key the NF-e key, or empty when the document has none of the right shape
   * @param invoice empty when a field of it, {@code status} apart, is absent, empty or comes twice
   * @param event empty when a field of it is absent, empty or comes twice
   */
  public record Document(
      Optional<String> nsu,
      Optional<String> schema,
      DocumentType type,
      Optional<String> xml,
      Optional<String> key,
      Optional<InvoiceSummary> invoice,
      Optional<EventSummary> event) {}

  /**
   * The answer of {@link #listSince} (receivedInvoice.R7).
   *
   * @param documents at most 50, in the order sent
   * @param lastNsu keep it, and send it as the next {@code afterNsu}
   * @param maxNsu the last NSU the service has for the company
   * @param hasMore when false, wait one hour before the next call: an earlier one blocks the CNPJ
   */
  public record Page(List<Document> documents, String lastNsu, String maxNsu, boolean hasMore) {}

  /** The checked options: the client, and the roots of the fake server, or none. */
  private record Options(Http.Client client, List<X509Certificate> roots) {}

  /** One of the three queries: the argument it is about, its check and its element. */
  private record Query(String field, Supplier<String> check, String xml) {}

  /** The {@code retDistDFeInt}, its documents (none for 137 and 217), and the value asked for. */
  private record Answer(Element element, List<Document> documents, String asked) {}

  /** As {@link #listSince(ListSinceRequest, ReceivedInvoiceOptions)}, with the default options. */
  public static Page listSince(@Nullable ListSinceRequest request) {
    return listSince(request, null);
  }

  /**
   * The next documents after an NSU, at most 50.
   *
   * <p>Keep {@code lastNsu} and send it as the next {@code afterNsu}. When {@code hasMore} is
   * false, wait one hour: a call before that, or out of order, blocks the CNPJ for one hour, and
   * each call during the block starts the hour again. After 60 days without a call for a CPF or a
   * base CNPJ (its first 8 characters) the service stops giving it NSU, and what comes until the
   * next call never gets one (receivedInvoice.R7).
   */
  public static Page listSince(
      @Nullable ListSinceRequest request, @Nullable ReceivedInvoiceOptions options) {
    String fn = "receivedInvoice.listSince";
    Options checked = optionsOf(fn, options);
    ListSinceRequest given = required(fn, request);
    Query query =
        new Query(
            "afterNsu",
            () -> nsuOf(fn, "afterNsu", given.afterNsu),
            "<distNSU><ultNSU>%s</ultNSU></distNSU>");
    Answer answer = ask(fn, checked, given, query);
    String lastNsu = replyNsu(fn, answer.element(), "ultNSU");
    String maxNsu = replyNsu(fn, answer.element(), "maxNSU");
    // Only a 138 has documents: after a 137 the caller waits, whatever its numbers.
    boolean hasMore =
        !answer.documents().isEmpty() && Long.parseLong(lastNsu) < Long.parseLong(maxNsu);
    return new Page(answer.documents(), lastNsu, maxNsu, hasMore);
  }

  /** As {@link #getByNsu(GetByNsuRequest, ReceivedInvoiceOptions)}, with the default options. */
  public static Optional<Document> getByNsu(@Nullable GetByNsuRequest request) {
    return getByNsu(request, null);
  }

  /**
   * The document of one NSU, or empty. The service allows 20 calls an hour: count the ones of
   * {@code getByNsu} and {@code getByKey} together (receivedInvoice.R7).
   */
  public static Optional<Document> getByNsu(
      @Nullable GetByNsuRequest request, @Nullable ReceivedInvoiceOptions options) {
    String fn = "receivedInvoice.getByNsu";
    Options checked = optionsOf(fn, options);
    GetByNsuRequest given = required(fn, request);
    Query query =
        new Query("nsu", () -> nsuOf(fn, "nsu", given.nsu), "<consNSU><NSU>%s</NSU></consNSU>");
    Answer answer = ask(fn, checked, given, query);
    Optional<Document> document = answer.documents().stream().findFirst();
    if (document
        .flatMap(Document::nsu)
        .filter(nsu -> !sameNumber(nsu, answer.asked()))
        .isPresent()) {
      throw badShape(fn);
    }
    return document;
  }

  /** As {@link #getByKey(GetByKeyRequest, ReceivedInvoiceOptions)}, with the default options. */
  public static Optional<Document> getByKey(@Nullable GetByKeyRequest request) {
    return getByKey(request, null);
  }

  /**
   * The invoice of one key, or empty. The service allows 20 calls an hour: count the ones of {@code
   * getByNsu} and {@code getByKey} together (receivedInvoice.R7).
   */
  public static Optional<Document> getByKey(
      @Nullable GetByKeyRequest request, @Nullable ReceivedInvoiceOptions options) {
    String fn = "receivedInvoice.getByKey";
    Options checked = optionsOf(fn, options);
    GetByKeyRequest given = required(fn, request);
    Query query =
        new Query("key", () -> keyOf(fn, given.key), "<consChNFe><chNFe>%s</chNFe></consChNFe>");
    Answer answer = ask(fn, checked, given, query);
    Optional<Document> document = answer.documents().stream().findFirst();
    if (document.flatMap(Document::key).filter(key -> !key.equals(answer.asked())).isPresent()) {
      throw badShape(fn);
    }
    return document;
  }

  /** The options, or {@code invalid_argument} for an address out of the closed list (R1). */
  private static Options optionsOf(String fn, @Nullable ReceivedInvoiceOptions given) {
    ReceivedInvoiceOptions options =
        given == null ? ReceivedInvoiceOptions.builder().build() : given;
    Optional<String> baseUrl = options.client.baseUrl();
    // Without baseUrl the address is the one of the environment, a field, checked after these.
    Http.Client client = Http.clientOf(fn, Environment.PRODUCTION.address, options.client);
    if (baseUrl.isPresent() && !FAKE_SERVER.matcher(baseUrl.get()).matches()) {
      throw badArgument(fn, "baseUrl", "R1", "must be https://127.0.0.1:<port>/");
    }
    if (baseUrl.isPresent() != options.serverCaPem.isPresent()) {
      throw badArgument(fn, "serverCaPem", "R1", "and baseUrl go together");
    }
    List<X509Certificate> roots =
        baseUrl.isEmpty()
            ? List.of()
            : ReceivedInvoiceTls.certificatesOf(
                new ReceivedInvoiceTls.Field(fn, "serverCaPem", "receivedInvoice.R1"),
                options.serverCaPem.get());
    return new Options(client, roots);
  }

  private static <T> T required(String fn, @Nullable T request) {
    if (request == null) {
      throw badArgument(fn, "request", "R3", "must not be null");
    }
    return request;
  }

  /** The CNPJ or CPF element (receivedInvoice.R3). */
  private static String taxIdXml(String fn, @Nullable String taxId) {
    String cnpj = DocumentNumbers.cnpjOf(taxId);
    // The check digits of an all-zero CNPJ are right, but no company has it.
    if (cnpj != null && !withoutZeros(cnpj).isEmpty()) {
      return "<CNPJ>" + cnpj + "</CNPJ>";
    }
    String cpf = DocumentNumbers.cpfOf(taxId);
    if (cpf == null) {
      throw badInput(fn, "taxId", "R3", "is not a valid CNPJ or CPF");
    }
    return "<CPF>" + cpf + "</CPF>";
  }

  /** The cUFAutor element, or nothing without a state (receivedInvoice.R3). */
  private static String stateXml(String fn, @Nullable String stateCode) {
    if (stateCode == null) {
      return "";
    }
    if (!STATE.matcher(stateCode).matches()) {
      throw badArgument(fn, "stateCode", "R3", "must be the IBGE code of a state");
    }
    return "<cUFAutor>" + stateCode + "</cUFAutor>";
  }

  /** An NSU with its 15 digits (receivedInvoice.R3). */
  private static String nsuOf(String fn, String field, @Nullable String value) {
    if (value == null || !NSU.matcher(value).matches()) {
      throw badArgument(fn, field, "R3", "must be text of 1 to 15 digits");
    }
    return "0".repeat(15 - value.length()) + value;
  }

  /** An NF-e key of model 55 (receivedInvoice.R3). */
  private static String keyOf(String fn, @Nullable String value) {
    String key = DocumentNumbers.nfeKeyOf(value);
    if (key == null || !key.startsWith("55", 20)) {
      throw badInput(fn, "key", "R3", "is not a valid key of model 55");
    }
    return key;
  }

  /** Checks the fields in their order, sends one query and reads the reply (R3, R4, R6). */
  private static Answer ask(
      String fn, Options options, ReceivedInvoiceRequest request, Query query) {
    String rule = "receivedInvoice.R2";
    var certificateField = new ReceivedInvoiceTls.Field(fn, "certificatePem", rule);
    final List<X509Certificate> chain =
        ReceivedInvoiceTls.certificatesOf(certificateField, request.certificatePem);
    var keyField = new ReceivedInvoiceTls.Field(fn, "privateKeyPem", rule);
    final PrivateKey key = ReceivedInvoiceTls.privateKeyOf(keyField, request.privateKeyPem);
    final String company = taxIdXml(fn, request.taxId);
    final String asked = query.check().get();
    final String state = stateXml(fn, request.stateCode);
    // These need two fields, so they come after all of them (C-SIG-12).
    ReceivedInvoiceTls.requirePair(keyField, chain.get(0), key);
    SSLContext context =
        ReceivedInvoiceTls.contextOf(certificateField, chain, key, options.roots());
    // Every value here has passed a pattern of digits and capital letters: none needs an escape.
    String body =
        "<?xml version=\"1.0\" encoding=\"utf-8\"?><soap:Envelope xmlns:soap=\""
            + SOAP
            + "\"><soap:Body><nfeDistDFeInteresse xmlns=\""
            + WSDL
            + "\"><nfeDadosMsg><distDFeInt xmlns=\""
            + NFE
            + "\" versao=\"1.01\"><tpAmb>"
            + request.environment.code
            + "</tpAmb>"
            + state
            + company
            + String.format(query.xml(), asked)
            + "</distDFeInt></nfeDadosMsg></nfeDistDFeInteresse></soap:Body></soap:Envelope>";
    Http.Client given = options.client();
    String root = options.roots().isEmpty() ? request.environment.address : given.baseUrl();
    Http.Reply reply =
        send(
            ReceivedInvoiceTls.connector.apply(context),
            new Http.Client(fn, root, given.timeout(), given.userAgent()),
            body);
    if (reply.status() != 200) {
      throw upstream(fn, "HTTP " + reply.status());
    }
    return read(fn, query.field(), asked, reply.text());
  }

  /** Sends the one request, and closes the client, so that nothing keeps the key. */
  private static Http.Reply send(HttpClient via, Http.Client client, String body) {
    try {
      return Http.request(
          via, client, new Http.Send(PATH, new Http.Form(body, HEADERS, true), MAX_REPLY));
    } finally {
      via.shutdownNow();
    }
  }

  /** The answer in a SOAP reply and its documents, or its error (R5, R6). */
  private static Answer read(String fn, String field, String asked, String text) {
    Element root = Xml.rootOf(text, MAX_TAGS);
    if (root == null || !Xml.isNamed(root, SOAP, "Envelope")) {
      throw badShape(fn);
    }
    Element body = Xml.elementAt(root, SOAP, "Body");
    Element result =
        Xml.elementAt(body, WSDL, "nfeDistDFeInteresseResponse", "nfeDistDFeInteresseResult");
    Element answer = Xml.elementAt(result, NFE, "retDistDFeInt");
    String status = textAt(answer, "cStat");
    if (answer == null || status == null || !STATUS.matcher(status).matches()) {
      throw badShape(fn);
    }
    boolean listed = "afterNsu".equals(field);
    // A 656 counts whatever else is wrong: the caller must wait.
    if ("656".equals(status)) {
      // A caller who lost the position starts again from the one of a 656 (NT, 3.11.4.1).
      throw tooMany(fn, listed ? positionAt(answer, "ultNSU") : "");
    }
    if (Stream.of("ultNSU", "maxNSU", "loteDistDFeInt")
        .anyMatch(name -> Xml.childrenOf(answer, NFE, name).size() > 1)) {
      throw badShape(fn);
    }
    // A list has no "none", and it sends no key, so a 217 there is no answer to it.
    if ("137".equals(status) || ("217".equals(status) && !listed)) {
      return new Answer(answer, List.of(), asked);
    }
    if (!"138".equals(status)) {
      throw refusal(fn, field, status);
    }
    Element batch = Xml.elementAt(answer, NFE, "loteDistDFeInt");
    List<Element> zipped = batch == null ? List.of() : Xml.childrenOf(batch, NFE, "docZip");
    if (zipped.isEmpty() || zipped.size() > (listed ? PAGE_SIZE : 1)) {
      throw badShape(fn);
    }
    return new Answer(
        answer, zipped.stream().map(ReceivedInvoiceDocument::documentOf).toList(), asked);
  }

  private static BrasilInterfaceApiException tooMany(String fn, String last) {
    String known = NSU.matcher(last).matches() ? "; the last NSU is " + last : "";
    return new BrasilInterfaceApiException(
        ApiErrorKind.RATE_LIMITED,
        fn,
        "receivedInvoice.R6",
        fn + ": cStat 656: too many queries, wait one hour" + known,
        Optional.empty(),
        Optional.of(Duration.ofHours(1)));
  }

  /** The error of a cStat, in our own words: the server's may quote the request (R6). */
  private static BrasilInterfaceApiException refusal(String fn, String field, String status) {
    String code = "cStat " + status;
    if (AUTH.matcher(status).matches()) {
      return Http.error(
          ApiErrorKind.AUTH, fn, "receivedInvoice.R6", code + ": the certificate was refused");
    }
    if ("489".equals(status) || "490".equals(status)) {
      return badInput(fn, "taxId", "R6", "was refused, " + code);
    }
    // A code about an argument that the function does not have is no answer to it.
    boolean byKey = "key".equals(field);
    if ("589".equals(status) && !byKey) {
      return badInput(fn, field, "R6", "is over the last NSU, " + code);
    }
    if (byKey && BAD_KEY.matcher(status).matches()) {
      return badInput(fn, field, "R6", "gives no invoice, " + code);
    }
    return upstream(fn, code + ": the query was refused");
  }

  /** The text of an NSU, without the XML spaces around it (receivedInvoice.R6). */
  private static String positionAt(Element answer, String name) {
    String text = textAt(answer, name);
    return text == null ? "" : OUTER_SPACES.matcher(text).replaceAll("");
  }

  /** An NSU of the reply, or {@code upstream}. */
  private static String replyNsu(String fn, Element answer, String name) {
    String nsu = positionAt(answer, name);
    if (!NSU.matcher(nsu).matches()) {
      throw badShape(fn);
    }
    return nsu;
  }

  private static String withoutZeros(String text) {
    return ZEROS.matcher(text).replaceFirst("");
  }

  /** Compares two NSU as numbers. The one of a document may have any length. */
  private static boolean sameNumber(String nsu, String asked) {
    return DIGITS.matcher(nsu).matches() && withoutZeros(nsu).equals(withoutZeros(asked));
  }

  private static BrasilInterfaceApiException badArgument(
      String fn, String field, String rule, String what) {
    return Http.invalidArgument(
        fn, field, "receivedInvoice." + rule, fn + ": " + field + " " + what);
  }

  private static BrasilInterfaceApiException badInput(
      String fn, String field, String rule, String what) {
    return Http.invalidInput(fn, field, "receivedInvoice." + rule, fn + ": " + field + " " + what);
  }

  private static BrasilInterfaceApiException upstream(String fn, String what) {
    return Http.error(ApiErrorKind.UPSTREAM, fn, "receivedInvoice.R6", what);
  }

  private static BrasilInterfaceApiException badShape(String fn) {
    return upstream(fn, "the reply does not have the expected shape");
  }
}
