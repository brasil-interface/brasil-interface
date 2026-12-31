package br.com.brasilinterface.apis;

import static br.com.brasilinterface.apis.ReceivedInvoiceCases.COMPANY;
import static br.com.brasilinterface.apis.ReceivedInvoiceCases.HIDDEN;
import static br.com.brasilinterface.apis.ReceivedInvoiceCases.MIDDLE;
import static br.com.brasilinterface.apis.ReceivedInvoiceCases.ROOT;
import static br.com.brasilinterface.apis.ReceivedInvoiceCases.SERVER;
import static br.com.brasilinterface.apis.ReceivedInvoiceCases.SERVER_ROOT;
import static br.com.brasilinterface.apis.ReceivedInvoiceCases.call;
import static br.com.brasilinterface.apis.ReceivedInvoiceCases.optionsOf;
import static br.com.brasilinterface.apis.ReceivedInvoiceCases.refused;
import static br.com.brasilinterface.apis.ReceivedInvoiceCases.requestOf;
import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertTimeout;
import static org.junit.jupiter.api.Assertions.assertTrue;

import br.com.brasilinterface.apis.ReceivedInvoiceServer.Seen;
import java.io.ByteArrayOutputStream;
import java.io.OutputStream;
import java.io.PrintStream;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.ProxySelector;
import java.net.URI;
import java.net.http.HttpClient;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyPair;
import java.security.KeyStore;
import java.security.cert.X509Certificate;
import java.time.Duration;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.function.Function;
import javax.net.ssl.SSLContext;
import jdk.jfr.Recording;
import jdk.jfr.consumer.RecordingFile;
import org.jspecify.annotations.Nullable;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.junit.jupiter.api.parallel.Isolated;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.junit.jupiter.params.provider.ValueSource;

/**
 * The parts of receivedInvoice of Java alone: the wire, the TLS, the key, what stays hidden. What
 * every language must answer alike is in ReceivedInvoiceCasesTest. Isolated: it replaces the
 * streams of the process.
 */
@Isolated
class ReceivedInvoiceTest {
  private static final String HEAD = "HTTP/1.1 200 OK\r\n";
  private static final Map<?, ?> EMPTY = Map.of("text", "empty");
  private static final String ANSWER = ReceivedInvoiceCases.textOf(EMPTY);
  private static final String LIST = "listSince";

  private ReceivedInvoiceServer server;

  @BeforeEach
  void start() throws Exception {
    server = new ReceivedInvoiceServer(SERVER, ROOT.certificate());
    server.serve(200, Map.of(), ANSWER);
  }

  @AfterEach
  void stop() {
    server.close();
  }

  private static BrasilInterfaceApiException failure(String url, Map<?, ?> change) {
    return refused(() -> call(LIST, requestOf(LIST, change), optionsOf(url, null).build()));
  }

  private static void network(BrasilInterfaceApiException error) {
    assertEquals(ApiErrorKind.NETWORK, error.getKind());
    assertEquals("C-ERR-2", error.getRule());
    assertNull(error.getCause());
  }

  private static void badArgument(BrasilInterfaceApiException error, String field) {
    assertEquals(ApiErrorKind.INVALID_ARGUMENT, error.getKind());
    assertEquals("receivedInvoice.R2", error.getRule());
    assertEquals(Optional.of(field), error.getField());
  }

  private static Map<String, String> pair(Issued own) {
    return Map.of("certificatePem", own.certificatePem(), "privateKeyPem", own.keyPem());
  }

  // ---- the TLS

  @Test
  void refusesServersOfAnotherRootOrAddress() throws Exception {
    List<Issued> wrong =
        List.of(Issued.root("Another CA").server(127, 0, 0, 1), SERVER_ROOT.server(127, 0, 0, 2));
    for (Issued own : wrong) {
      try (var other = new ReceivedInvoiceServer(own, ROOT.certificate())) {
        network(failure(other.baseUrl(), Map.of()));
        assertEquals(List.of(), other.seen);
      }
    }
  }

  /** The real addresses use the roots of the platform, which do not have the one of the server. */
  @Test
  void trustsThePlatformWithNoRootOfItsOwn() throws Exception {
    var field = new ReceivedInvoiceTls.Field("fn", "certificatePem", "receivedInvoice.R2");
    List<X509Certificate> chain = List.of(COMPANY.certificate());
    var key = COMPANY.keys().getPrivate();
    SSLContext platform = ReceivedInvoiceTls.contextOf(field, chain, key, List.of());
    var options = ClientOptions.builder().baseUrl(server.baseUrl()).build();
    Http.Client client = Http.clientOf("fn", "", options);
    var send = new Http.Send("/", new Http.Form("", Map.of(), true), 1);
    try (var via = ReceivedInvoiceTls.clientOf(platform)) {
      network(refused(() -> Http.request(via, client, send)));
      assertEquals(List.of(), server.seen);
      assertEquals("HTTPS", via.sslParameters().getEndpointIdentificationAlgorithm());
      assertArrayEquals(new String[] {"TLSv1.3", "TLSv1.2"}, via.sslParameters().getProtocols());
      assertSame(HttpClient.Builder.NO_PROXY, via.proxy().orElseThrow());
    }
  }

  /**
   * With no root of its own, the call trusts what the platform does: here, the fake server. When
   * the JDK cannot read that trust store, it trusts no server.
   */
  @ParameterizedTest
  @CsvSource({
    "good, invented, PKCS12",
    "damaged file, invented, PKCS12",
    "wrong password, another, PKCS12",
    "unknown type, invented, Unknown",
  })
  void trustsWhatThePlatformTrusts(String id, String password, String type, @TempDir Path folder)
      throws Exception {
    Path file = folder.resolve("roots.p12");
    KeyStore store = KeyStore.getInstance("PKCS12");
    store.load(null, null);
    store.setCertificateEntry("root", SERVER_ROOT.certificate());
    try (OutputStream out = Files.newOutputStream(file)) {
      store.store(out, "invented".toCharArray());
    }
    if ("damaged file".equals(id)) {
      Files.write(file, new byte[] {1});
    }
    Map<String, String> usual = new HashMap<>();
    Map<String, String> roots =
        Map.of(
            "trustStore", file.toString(), "trustStorePassword", password, "trustStoreType", type);
    roots.forEach(
        (name, value) -> usual.put(name, System.setProperty("javax.net.ssl." + name, value)));
    try {
      var field = new ReceivedInvoiceTls.Field("fn", "certificatePem", "receivedInvoice.R2");
      var key = COMPANY.keys().getPrivate();
      SSLContext platform =
          ReceivedInvoiceTls.contextOf(
              field, List.of(COMPANY.certificate(), MIDDLE.certificate()), key, List.of());
      var client =
          Http.clientOf("fn", "", ClientOptions.builder().baseUrl(server.baseUrl()).build());
      var send = new Http.Send("/", new Http.Form("", Map.of(), true), Http.MEBIBYTE);
      try (var via = ReceivedInvoiceTls.clientOf(platform)) {
        if ("good".equals(id)) {
          assertEquals(200, Http.request(via, client, send).status());
        } else {
          network(refused(() -> Http.request(via, client, send)));
          assertEquals(List.of(), server.seen);
        }
      }
    } finally {
      usual.forEach(
          (name, value) -> {
            System.clearProperty("javax.net.ssl." + name);
            if (value != null) {
              System.setProperty("javax.net.ssl." + name, value);
            }
          });
    }
  }

  @Test
  void showsTheWholeChainToAnyServer() throws Exception {
    // This one names an authority that the chain does not have.
    var naming = new ReceivedInvoiceServer.Naming(SERVER_ROOT.certificate());
    try (var other = new ReceivedInvoiceServer(SERVER, naming)) {
      other.serve(200, Map.of(), ANSWER);
      call(LIST, requestOf(LIST, Map.of()), optionsOf(other.baseUrl(), null).build());
      Seen seen = other.seen.get(0);
      assertEquals(List.of(COMPANY.certificate(), MIDDLE.certificate()), seen.client());
    }
  }

  /** As a server does that knows the address first: a renegotiation of TLS 1.2. */
  @Test
  void showsTheCertificateToServersThatAskAfterTheRequest() {
    server.asksLate();
    call(LIST, requestOf(LIST, Map.of()), optionsOf(server.baseUrl(), null).build());
    assertEquals(COMPANY.certificate(), server.seen.get(0).client().get(0));
  }

  @ParameterizedTest
  @CsvSource({"RSA, 2048", "EC, 384", "Ed25519, 255"})
  void takesEachKindOfKey(String algorithm, int bits) {
    Issued own = ROOT.company("OUTRA", Issued.keysOf(algorithm, bits));
    call(LIST, requestOf(LIST, pair(own)), optionsOf(server.baseUrl(), null).build());
    assertEquals(List.of(own.certificate()), server.seen.get(0).client());
  }

  /** The JDK would refuse it only in the middle of the connection (receivedInvoice.R2). */
  @Test
  void refusesWeakCertificatesBeforeTheRequest() {
    KeyPair weak = Issued.keysOf("RSA", 512);
    badArgument(failure(server.baseUrl(), pair(ROOT.company("OUTRA", weak))), "certificatePem");
    assertEquals(List.of(), server.seen);
  }

  @Test
  void saysHowToTurnAnotherKeyIntoPkcs8() {
    for (String label : List.of("RSA PRIVATE KEY", "EC PRIVATE KEY", "ENCRYPTED PRIVATE KEY")) {
      String pem = Issued.pem(label, COMPANY.keys().getPrivate().getEncoded());
      var error = failure(server.baseUrl(), Map.of("privateKeyPem", pem));
      badArgument(error, "privateKeyPem");
      assertTrue(
          Objects.requireNonNull(error.getMessage())
              .contains("openssl pkcs8 -topk8 -nocrypt -in key.pem -out key8.pem"));
    }
  }

  /** The JDK would leave it out, and the server would then refuse the company. */
  @Test
  void refusesPemCutShort() {
    String cut = COMPANY.certificatePem() + MIDDLE.certificatePem().replace("-----END", "");
    badArgument(failure(server.baseUrl(), Map.of("certificatePem", cut)), "certificatePem");
  }

  /** Whatever the JDK says of a damaged certificate, the caller gets the field (R1, R2). */
  @ParameterizedTest
  @ValueSource(strings = {"certificatePem", "serverCaPem"})
  void damagedCertificatesNeverGiveAnotherError(String field) throws Exception {
    boolean own = "certificatePem".equals(field);
    byte[] good = (own ? COMPANY : SERVER_ROOT).certificate().getEncoded();
    Function<SSLContext, HttpClient> real = ReceivedInvoiceTls.connector;
    int refused = 0;
    try (var fake = new DefaultHostTest.Canned(ANSWER)) {
      ReceivedInvoiceTls.connector = context -> fake;
      for (int i = 0; i < good.length; i++) {
        byte[] bad = good.clone();
        bad[i] ^= (byte) 0x15;
        Map<String, String> change = Map.of(field, Issued.pem("CERTIFICATE", bad));
        var request = requestOf(LIST, own ? change : Map.of());
        var options = optionsOf("https://127.0.0.1:1/", own ? null : change).build();
        try {
          call(LIST, request, options);
        } catch (BrasilInterfaceApiException e) {
          refused++;
          assertEquals(ApiErrorKind.INVALID_ARGUMENT, e.getKind());
          // A damaged public key is one that the private key does not match.
          boolean another = own && e.getField().equals(Optional.of("privateKeyPem"));
          assertTrue(another || e.getField().equals(Optional.of(field)), e::getMessage);
        }
      }
    } finally {
      ReceivedInvoiceTls.connector = real;
    }
    assertTrue(refused > 50, "refused " + refused);
  }

  @Test
  void refusesKeysOfAnUnknownKind() {
    KeyPair other = Issued.keysOf("X25519", 255);
    String pem = Issued.pem("PRIVATE KEY", other.getPrivate().getEncoded());
    badArgument(failure(server.baseUrl(), Map.of("privateKeyPem", pem)), "privateKeyPem");
  }

  @Test
  void theOnePairHasOneNameAndIsNoServer() {
    var own =
        new ReceivedInvoiceTls.OnePair(List.of(COMPANY.certificate()), COMPANY.keys().getPrivate());
    String name = own.chooseClientAlias(new String[] {"EC"}, null, null);
    assertArrayEquals(new String[] {name}, own.getClientAliases("EC", null));
    assertArrayEquals(new String[0], own.getServerAliases("EC", null));
    assertNull(own.chooseServerAlias("EC", null, null));
  }

  // ---- the wire

  @Test
  void sendsTheUserAgentAndItsOwnAccept() {
    var options = optionsOf(server.baseUrl(), null).userAgent("invented").build();
    call(LIST, requestOf(LIST, Map.of()), options);
    Map<String, String> headers = server.seen.get(0).headers();
    assertEquals("invented", headers.get("user-agent"));
    assertEquals("text/xml", headers.get("accept"));
  }

  /** A client that stays open keeps its thread, and the key with it. */
  @Test
  void closesTheClientAfterEachCall() throws Exception {
    Function<SSLContext, HttpClient> real = ReceivedInvoiceTls.connector;
    List<HttpClient> made = new ArrayList<>();
    try {
      ReceivedInvoiceTls.connector =
          context -> {
            made.add(real.apply(context));
            return made.get(made.size() - 1);
          };
      call(LIST, requestOf(LIST, Map.of()), optionsOf(server.baseUrl(), null).build());
      server.reply.set(out -> {});
      failure(server.baseUrl(), Map.of());
    } finally {
      ReceivedInvoiceTls.connector = real;
    }
    assertEquals(2, made.size());
    for (int i = 0; i < 2; i++) {
      assertTrue(made.get(i).awaitTermination(Duration.ofSeconds(2)));
    }
  }

  @Test
  void takesNoProxy() {
    ProxySelector usual = ProxySelector.getDefault();
    ProxySelector.setDefault(
        ProxySelector.of(new InetSocketAddress(InetAddress.getLoopbackAddress(), 9)));
    try {
      call(LIST, requestOf(LIST, Map.of()), optionsOf(server.baseUrl(), null).build());
    } finally {
      ProxySelector.setDefault(usual);
    }
    assertEquals(1, server.seen.size());
  }

  @Test
  void closedConnectionsAndCutRepliesAreNetworkWithOneRequest() {
    for (String start : List.of("", "HTTP/1.1 bad", HEAD + "content-length: 99999\r\n\r\n")) {
      server.seen.clear();
      String sent = start + (start.isEmpty() ? "" : ANSWER);
      server.reply.set(out -> out.write(sent.getBytes(StandardCharsets.UTF_8)));
      network(failure(server.baseUrl(), Map.of()));
      assertEquals(1, server.seen.size());
    }
  }

  @Test
  void repliesThatAreNotUtf8AreUpstream() {
    byte[] body =
        ANSWER
            .replace("motive", "motive é")
            .getBytes(StandardCharsets.ISO_8859_1); // e with an accent
    server.reply.set(
        out -> {
          out.write(
              (HEAD + "content-length: " + body.length + "\r\n\r\n")
                  .getBytes(StandardCharsets.UTF_8));
          out.write(body);
        });
    BrasilInterfaceApiException error = failure(server.baseUrl(), Map.of());
    assertEquals(ApiErrorKind.UPSTREAM, error.getKind());
    assertEquals("C-ERR-2", error.getRule());
  }

  /** The reply is read up to 16 MiB, not to its end or the time limit (receivedInvoice.R4). */
  @Test
  void stopsReadingAtTheLimit() {
    AtomicInteger sent = new AtomicInteger();
    server.reply.set(
        out -> {
          out.write((HEAD + "transfer-encoding: chunked\r\n\r\n").getBytes(StandardCharsets.UTF_8));
          for (int i = 0; i < 64; i++) {
            out.write("100000\r\n".getBytes(StandardCharsets.UTF_8));
            out.write(" ".repeat(Http.MEBIBYTE).getBytes(StandardCharsets.UTF_8));
            out.write("\r\n".getBytes(StandardCharsets.UTF_8));
            sent.incrementAndGet();
          }
        });
    BrasilInterfaceApiException error = failure(server.baseUrl(), Map.of());
    assertEquals(ApiErrorKind.UPSTREAM, error.getKind());
    assertEquals("C-ERR-2", error.getRule());
    // What the sockets hold comes on top of the 16.
    assertTrue(sent.get() < 32, () -> sent + " MiB");
  }

  @ParameterizedTest
  @ValueSource(strings = {"", HEAD + "content-length: 1000\r\n\r\n"})
  void theTimeLimitIsForTheWholeReply(String start) {
    CountDownLatch done = new CountDownLatch(1);
    server.reply.set(
        out -> {
          out.write(start.getBytes(StandardCharsets.UTF_8));
          out.flush();
          try {
            while (!done.await(50, TimeUnit.MILLISECONDS)) {
              out.write(start.isEmpty() ? new byte[0] : new byte[] {' '});
              out.flush();
            }
          } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
          }
        });
    var options = optionsOf(server.baseUrl(), null).timeout(Duration.ofMillis(500)).build();
    BrasilInterfaceApiException error =
        assertTimeout(
            Duration.ofSeconds(5),
            () -> refused(() -> call(LIST, requestOf(LIST, Map.of()), options)));
    done.countDown();
    assertEquals(ApiErrorKind.TIMEOUT, error.getKind());
    assertEquals(1, server.seen.size());
  }

  // ---- what stays hidden (R10)

  @Test
  void writesNoFileAndNoLog(@TempDir Path folder) throws Exception {
    Path events = folder.resolve("events.jfr");
    Path control = folder.resolve("control");
    List<PrintStream> usual = List.of(System.out, System.err);
    ByteArrayOutputStream shown = new ByteArrayOutputStream();
    try (var stream = new PrintStream(shown, true, StandardCharsets.UTF_8);
        var recording = new Recording()) {
      recording.enable("jdk.FileWrite").withoutThreshold();
      System.setOut(stream);
      System.setErr(stream);
      recording.start();
      call(LIST, requestOf(LIST, Map.of()), optionsOf(server.baseUrl(), null).build());
      server.serve(200, Map.of(), "<not XML 12ABC34501DE35");
      failure(server.baseUrl(), Map.of());
      Files.writeString(control, "seen");
      recording.stop();
      recording.dump(events);
    } finally {
      System.setOut(usual.get(0));
      System.setErr(usual.get(1));
    }
    assertEquals("", shown.toString(StandardCharsets.UTF_8));
    List<String> written =
        RecordingFile.readAllEvents(events).stream().map(e -> e.getString("path")).toList();
    assertEquals(List.of(control.toString()), written);
  }

  @ParameterizedTest
  @ValueSource(strings = {LIST, "getByNsu", "getByKey"})
  void requestsShowNothingSecret(String fn) {
    String shown = String.valueOf(requestOf(fn, Map.of()));
    assertEquals(List.of(), HIDDEN.stream().filter(shown::contains).toList());
    assertFalse(shown.contains("PRIVATE"));
    assertTrue(shown.endsWith("[environment=PRODUCTION, stateCode=null]"), shown);
  }

  /** Without options they ask the real service, so nothing is sent: the client is another one. */
  @Test
  void theShortFormsUseTheRealAddress() {
    Function<SSLContext, HttpClient> real = ReceivedInvoiceTls.connector;
    try (var fake = new DefaultHostTest.Canned(ANSWER)) {
      ReceivedInvoiceTls.connector = context -> fake;
      ReceivedInvoice.listSince((ListSinceRequest) requestOf(LIST, Map.of()));
      ReceivedInvoice.getByNsu((GetByNsuRequest) requestOf("getByNsu", Map.of()));
      ReceivedInvoice.getByKey((GetByKeyRequest) requestOf("getByKey", Map.of()));
      var hosts = fake.uris.stream().map(URI::getHost).toList();
      assertEquals(Collections.nCopies(3, "www1.nfe.fazenda.gov.br"), hosts);
    } finally {
      ReceivedInvoiceTls.connector = real;
    }
  }

  @ParameterizedTest
  @ValueSource(strings = {"certificatePem", "privateKeyPem", "taxId"})
  void requiredFieldsCannotBeNull(String field) {
    Map<String, @Nullable String> change = new HashMap<>();
    change.put(field, null);
    assertEquals(Optional.of(field), failure(server.baseUrl(), change).getField());
    assertEquals(List.of(), server.seen);
  }

  /** Spaces and comments between the elements do not count (receivedInvoice.R5). */
  @Test
  void readsRepliesWithSpacesBetweenTheElements() {
    server.serve(200, Map.of(), ANSWER.replace("><", ">\n  <!-- x --><"));
    Object page = call(LIST, requestOf(LIST, Map.of()), optionsOf(server.baseUrl(), null).build());
    assertEquals(
        new ReceivedInvoice.Page(List.of(), "000000000000007", "000000000000007", false), page);
  }
}
