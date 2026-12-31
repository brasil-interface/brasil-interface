package br.com.brasilinterface.apis;

import br.com.brasilinterface.apis.ReceivedInvoice.Document;
import br.com.brasilinterface.apis.ReceivedInvoice.DocumentType;
import br.com.brasilinterface.apis.ReceivedInvoice.EventSummary;
import br.com.brasilinterface.apis.ReceivedInvoice.InvoiceStatus;
import br.com.brasilinterface.apis.ReceivedInvoice.InvoiceSummary;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.Base64;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.regex.Pattern;
import java.util.stream.Stream;
import java.util.zip.GZIPInputStream;
import org.jspecify.annotations.Nullable;
import org.w3c.dom.Attr;
import org.w3c.dom.Element;

/** The documents of a reply of {@link ReceivedInvoice} (receivedInvoice.R5, R8, R9). */
final class ReceivedInvoiceDocument {
  /** The namespace of the reply and of every document. */
  static final String NFE = "http://www.portalfiscal.inf.br/nfe";

  private static final int MAX_DOCUMENT = Http.MEBIBYTE; // after gzip (receivedInvoice.R4)
  private static final int MAX_TAGS = 150_000; // receivedInvoice.R5
  private static final Pattern XML_SPACES = Pattern.compile("[ \t\r\n]+");
  private static final Pattern KEY = Pattern.compile("[0-9]{6}[0-9A-Z]{12}[0-9]{26}");
  private static final String KEY_ID = "NFe";
  // The cStat of a protocol: MOC 7.0, Anexo I, 4.4.1 and 4.4.3.
  private static final Map<String, InvoiceStatus> PROTOCOL_STATUS =
      Map.of(
          "100", InvoiceStatus.AUTHORIZED,
          "150", InvoiceStatus.AUTHORIZED,
          "101", InvoiceStatus.CANCELLED,
          "151", InvoiceStatus.CANCELLED,
          "110", InvoiceStatus.DENIED,
          "301", InvoiceStatus.DENIED,
          "302", InvoiceStatus.DENIED,
          "303", InvoiceStatus.DENIED);
  // The cSitNFe of a summary: NT 2014.002, 3.11.1.
  private static final Map<String, InvoiceStatus> SUMMARY_STATUS =
      Map.of(
          "1", InvoiceStatus.AUTHORIZED,
          "2", InvoiceStatus.DENIED,
          "3", InvoiceStatus.CANCELLED);

  private ReceivedInvoiceDocument() {}

  /** What the XML of a document says. */
  private record Content(
      DocumentType type,
      @Nullable String key,
      @Nullable InvoiceSummary invoice,
      @Nullable EventSummary event) {}

  /** The text at a path of NF-e elements, or null when absent, empty or there twice. */
  static @Nullable String textAt(@Nullable Element start, String... path) {
    Element element = Xml.elementAt(start, NFE, path);
    String text = element == null ? null : Xml.textOf(element);
    return "".equals(text) ? null : text;
  }

  /** The document of a docZip. One that cannot be read is {@code UNREADABLE}, with no error. */
  static Document documentOf(Element zipped) {
    String xml = unzipped(zipped);
    Element root = xml == null ? null : Xml.rootOf(xml, MAX_TAGS);
    Content content =
        root == null ? new Content(DocumentType.UNREADABLE, null, null, null) : contentOf(root);
    return new Document(
        attribute(zipped, "NSU"),
        attribute(zipped, "schema"),
        content.type(),
        Optional.ofNullable(xml),
        Optional.ofNullable(content.key()).filter(key -> KEY.matcher(key).matches()),
        Optional.ofNullable(content.invoice()),
        Optional.ofNullable(content.event()));
  }

  private static Optional<String> attribute(@Nullable Element element, String name) {
    return Optional.ofNullable(element)
        .map(found -> found.getAttributeNodeNS(null, name))
        .map(Attr::getValue);
  }

  /** The text of a docZip, or null for bad base64, gzip or UTF-8, or one too long. */
  private static @Nullable String unzipped(Element zipped) {
    String text = Xml.textOf(zipped);
    String base64 = text == null ? "" : XML_SPACES.matcher(text).replaceAll("");
    // The decoder of the JDK takes a text with no `=` at the end.
    if (base64.length() % 4 != 0) {
      return null;
    }
    try {
      byte[] bytes = gunzip(Base64.getDecoder().decode(base64));
      return StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString();
    } catch (IOException | IllegalArgumentException e) {
      return null;
    }
  }

  /** The text of a gzip of one or more members. It stops at the limit, before a gzip bomb ends. */
  private static byte[] gunzip(byte[] packed) throws IOException {
    try (Gzip gzip = new Gzip(packed)) {
      byte[] text = gzip.readNBytes(MAX_DOCUMENT + 1);
      // The JDK reads a first header with reserved flags (RFC 1952, 2.3.1.2).
      if (text.length > MAX_DOCUMENT || gzip.goesOn() || (packed[3] & 0xe0) != 0) {
        throw new IOException("over the limit, bytes after the end or unknown flags");
      }
      return text;
    }
  }

  /** The gzip of the JDK, which skips bytes after the end that are not gzip, and this tells it. */
  private static final class Gzip extends GZIPInputStream {
    private static final int TRAILER = 8;

    /** The buffer takes the whole text at once, so what is left over is all in the inflater. */
    Gzip(byte[] packed) throws IOException {
      super(new ByteArrayInputStream(packed), packed.length);
    }

    /** At the end: whether more than the trailer of the last member comes after its content. */
    boolean goesOn() {
      return inf.getRemaining() != TRAILER;
    }
  }

  private static Content contentOf(Element root) {
    if (!NFE.equals(root.getNamespaceURI())) {
      return new Content(DocumentType.OTHER, null, null, null);
    }
    return switch (root.getLocalName()) {
      case "nfeProc" -> invoiceOf(root);
      case "resNFe" ->
          new Content(
              DocumentType.INVOICE_SUMMARY,
              textAt(root, "chNFe"),
              summaryOf(
                  statusOf(SUMMARY_STATUS, textAt(root, "cSitNFe")),
                  taxIdAt(root),
                  textAt(root, "xNome"),
                  textAt(root, "dhEmi"),
                  textAt(root, "vNF")),
              null);
      case "procEventoNFe" -> eventOf(root);
      case "resEvento" ->
          new Content(
              DocumentType.EVENT_SUMMARY,
              textAt(root, "chNFe"),
              null,
              happeningOf(
                  textAt(root, "tpEvento"),
                  textAt(root, "nSeqEvento"),
                  textAt(root, "xEvento"),
                  textAt(root, "dhEvento"),
                  textAt(root, "nProt")));
      default -> new Content(DocumentType.OTHER, null, null, null);
    };
  }

  /** Reads an {@code nfeProc}. */
  private static Content invoiceOf(Element root) {
    Element info = Xml.elementAt(root, NFE, "NFe", "infNFe");
    Element issuer = Xml.elementAt(info, NFE, "emit");
    return new Content(
        DocumentType.INVOICE,
        attribute(info, "Id")
            .filter(id -> id.startsWith(KEY_ID))
            .map(id -> id.substring(KEY_ID.length()))
            .orElse(null),
        summaryOf(
            statusOf(PROTOCOL_STATUS, textAt(root, "protNFe", "infProt", "cStat")),
            taxIdAt(issuer),
            textAt(issuer, "xNome"),
            textAt(info, "ide", "dhEmi"),
            textAt(info, "total", "ICMSTot", "vNF")),
        null);
  }

  /** Reads a {@code procEventoNFe}. */
  private static Content eventOf(Element root) {
    Element info = Xml.elementAt(root, NFE, "evento", "infEvento");
    return new Content(
        DocumentType.EVENT,
        textAt(info, "chNFe"),
        null,
        happeningOf(
            textAt(info, "tpEvento"),
            textAt(info, "nSeqEvento"),
            textAt(info, "detEvento", "descEvento"),
            textAt(info, "dhEvento"),
            // The protocol of the event itself: detEvento may have the one of the invoice.
            textAt(root, "retEvento", "infEvento", "nProt")));
  }

  private static Optional<InvoiceStatus> statusOf(
      Map<String, InvoiceStatus> names, @Nullable String code) {
    return Optional.ofNullable(code).map(names::get);
  }

  /** The CNPJ or the CPF. A layout has one of them, so both is a field there twice. */
  private static @Nullable String taxIdAt(@Nullable Element start) {
    if (start == null) {
      return null;
    }
    List<String> names =
        Stream.of("CNPJ", "CPF")
            .filter(name -> !Xml.childrenOf(start, NFE, name).isEmpty())
            .toList();
    return names.size() == 1 ? textAt(start, names.get(0)) : null;
  }

  /** The fields of an invoice, or null when one has no value (receivedInvoice.R9). */
  private static @Nullable InvoiceSummary summaryOf(
      Optional<InvoiceStatus> status,
      @Nullable String taxId,
      @Nullable String name,
      @Nullable String issuedAt,
      @Nullable String total) {
    if (taxId == null || name == null || issuedAt == null || total == null) {
      return null;
    }
    return new InvoiceSummary(taxId, name, issuedAt, total, status);
  }

  /** The fields of an event, or null when one has no value (receivedInvoice.R9). */
  private static @Nullable EventSummary happeningOf(
      @Nullable String code,
      @Nullable String sequence,
      @Nullable String description,
      @Nullable String occurredAt,
      @Nullable String protocol) {
    if (code == null
        || sequence == null
        || description == null
        || occurredAt == null
        || protocol == null) {
      return null;
    }
    return new EventSummary(code, sequence, description, occurredAt, protocol);
  }
}
