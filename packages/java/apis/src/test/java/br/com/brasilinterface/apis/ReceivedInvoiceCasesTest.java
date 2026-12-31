package br.com.brasilinterface.apis;

import static br.com.brasilinterface.apis.ReceivedInvoiceCases.asSpec;
import static br.com.brasilinterface.apis.ReceivedInvoiceCases.call;
import static br.com.brasilinterface.apis.ReceivedInvoiceCases.check;
import static br.com.brasilinterface.apis.ReceivedInvoiceCases.map;
import static br.com.brasilinterface.apis.ReceivedInvoiceCases.optionsOf;
import static br.com.brasilinterface.apis.ReceivedInvoiceCases.refused;
import static br.com.brasilinterface.apis.ReceivedInvoiceCases.requestOf;
import static br.com.brasilinterface.apis.ReceivedInvoiceCases.string;
import static org.junit.jupiter.api.Assertions.assertEquals;

import br.com.brasilinterface.apis.ReceivedInvoiceServer.Seen;
import java.net.URI;
import java.net.http.HttpClient;
import java.util.List;
import java.util.Map;
import java.util.function.Function;
import java.util.stream.Stream;
import javax.net.ssl.SSLContext;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.parallel.Isolated;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.Arguments;
import org.junit.jupiter.params.provider.MethodSource;

/**
 * The cases of receivedInvoice that every language must answer alike. Isolated: it replaces what
 * makes the client.
 */
@Isolated
class ReceivedInvoiceCasesTest {
  private static final Map<?, ?> EMPTY = Map.of("text", "empty");
  private static ReceivedInvoiceServer server;

  @BeforeAll
  static void start() throws Exception {
    server =
        new ReceivedInvoiceServer(
            ReceivedInvoiceCases.SERVER, ReceivedInvoiceCases.ROOT.certificate());
  }

  @AfterAll
  static void stop() {
    server.close();
  }

  @BeforeEach
  void forget() {
    server.seen.clear();
    ReceivedInvoiceCases.serve(server, EMPTY);
  }

  private static Stream<Arguments> cases(String name) {
    return ReceivedInvoiceCases.of(name).stream().map(each -> Arguments.of(each.get("id"), each));
  }

  static Stream<Arguments> arguments() {
    return cases("arguments");
  }

  static Stream<Arguments> addresses() {
    return cases("addresses");
  }

  static Stream<Arguments> replies() {
    return ReceivedInvoiceCases.of("replies").stream()
        .flatMap(
            each ->
                map(each.get("expect")).entrySet().stream()
                    .map(e -> Arguments.of(each.get("id"), e.getKey(), each, e.getValue())));
  }

  @ParameterizedTest(name = "{0}")
  @MethodSource("arguments")
  void badArgumentsStopBeforeTheRequestAndGoodOnesSendThisOne(String id, Map<?, ?> each) {
    String fn = string(each, "fn");
    ReceivedInvoiceRequest request = requestOf(fn, each.get("request"));
    ReceivedInvoiceOptions options = optionsOf(server.baseUrl(), each.get("options")).build();
    Map<?, ?> expected = map(each.get("expect"));
    if (expected.containsKey("error")) {
      check(refused(() -> call(fn, request, options)), map(expected.get("error")));
      assertEquals(List.of(), server.seen);
      return;
    }
    call(fn, request, options);
    assertEquals(1, server.seen.size());
    Seen seen = server.seen.get(0);
    Map<?, ?> wire = map(ReceivedInvoiceCases.ALL.get("request"));
    map(wire.get("headers"))
        .forEach((name, value) -> assertEquals(value, seen.headers().get(name)));
    assertEquals(wire.get("method"), seen.method());
    assertEquals(wire.get("path"), seen.path());
    String content = string(expected, "sends");
    assertEquals(string(wire, "body").replace("{content}", content), seen.body());
    assertEquals(ReceivedInvoiceCases.COMPANY.certificate(), seen.client().get(0));
  }

  /** Nothing is sent: the client is another one here, so a broken check reaches no address. */
  @ParameterizedTest(name = "{0}")
  @MethodSource("addresses")
  void theAddressIsOneOfTheList(String id, Map<?, ?> each) {
    Function<SSLContext, HttpClient> real = ReceivedInvoiceTls.connector;
    try (var fake = new DefaultHostTest.Canned(ReceivedInvoiceCases.textOf(EMPTY))) {
      ReceivedInvoiceTls.connector = context -> fake;
      ReceivedInvoiceRequest request = requestOf("listSince", each.get("request"));
      ReceivedInvoiceOptions options = optionsOf(null, each.get("options")).build();
      Map<?, ?> expected = map(each.get("expect"));
      if (expected.containsKey("error")) {
        check(refused(() -> call("listSince", request, options)), map(expected.get("error")));
        assertEquals(List.of(), fake.uris);
      } else {
        call("listSince", request, options);
        assertEquals(List.of(URI.create(string(expected, "url"))), fake.uris);
      }
    } finally {
      ReceivedInvoiceTls.connector = real;
    }
  }

  @ParameterizedTest(name = "{0} {1}")
  @MethodSource("replies")
  void eachReplyGivesThisWithOneRequest(String id, String fn, Map<?, ?> each, Map<?, ?> expected) {
    Map<?, ?> reply = map(each.get("reply"));
    ReceivedInvoiceCases.serve(server, reply);
    ReceivedInvoiceRequest request = requestOf(fn, map(each.get("request")));
    ReceivedInvoiceOptions options = optionsOf(server.baseUrl(), null).build();
    if (expected.containsKey("error")) {
      check(refused(() -> call(fn, request, options)), map(expected.get("error")));
    } else {
      assertEquals(
          ReceivedInvoiceCases.returnsOf(expected.get("returns"), reply),
          asSpec(call(fn, request, options)));
    }
    assertEquals(1, server.seen.size());
  }
}
