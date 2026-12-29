package br.com.brasilinterface.apis;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.function.Executable;

/**
 * The request target, the base URL refusals, the Retry-After rules and the replies that go wrong on
 * the wire.
 */
class HttpWireTest {
  private static final Duration TWO_SECONDS = Duration.ofSeconds(2);
  private static final String OK = "HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok";

  private static Http.Client client(String url, Duration timeout) {
    return Http.clientOf(
        "t.get",
        "http://unused.invalid",
        ClientOptions.builder().baseUrl(url).timeout(timeout).build());
  }

  private static void assertKind(ApiErrorKind kind, Executable call) {
    assertEquals(kind, assertThrows(BrasilInterfaceApiException.class, call).getKind());
  }

  @Test
  void urlCharsThatJavaRefusesArePercentEncodedInTheTarget() throws Exception {
    try (LocalServer server = new LocalServer(LocalServer.reply(OK))) {
      Http.get(client(server.url() + "/a\"<>^`{|}[]b", TWO_SECONDS), "/x");
      assertEquals(
          "GET /a%22%3C%3E%5E%60%7B%7C%7D%5B%5Db/x HTTP/1.1", server.requestLines().get(0));
    }
  }

  private static Http.Client clientOf(String url) {
    return Http.clientOf(
        "t.get", "http://unused.invalid", ClientOptions.builder().baseUrl(url).build());
  }

  @Test
  void baseUrlWithUserInfoBackslashBadPortOrDotSegmentIsRefusedAndNeverShowsTheUserInfo() {
    for (String url :
        List.of(
            "http://user@127.0.0.1:1",
            "http://user:secret@127.0.0.1:1",
            "http://127.0.0.1:1\\x",
            "http://127.0.0.1:1/a\\b",
            "http://127.0.0.1:08080",
            "http://127.0.0.1:",
            "http://127.0.0.1:65536",
            "http://127.0.0.1:1/a/../b",
            "http://127.0.0.1:1/%2e%2E/b",
            "http://a%41.test")) {
      BrasilInterfaceApiException error =
          assertThrows(BrasilInterfaceApiException.class, () -> clientOf(url));
      assertEquals(ApiErrorKind.INVALID_ARGUMENT, error.getKind(), url);
      assertFalse(String.valueOf(error.getMessage()).contains("secret"), url);
      assertFalse(String.valueOf(error.getMessage()).contains("user"), url);
    }
  }

  @Test
  void underscoreHostIsInvalidArgumentBeforeAnyRequest() {
    BrasilInterfaceApiException error =
        assertThrows(BrasilInterfaceApiException.class, () -> clientOf("http://my_host.test:8080"));
    assertEquals(ApiErrorKind.INVALID_ARGUMENT, error.getKind());
    assertTrue(String.valueOf(error.getMessage()).contains("underscore"));
  }

  @Test
  void retryAfterDatesHaveOneOfTheSevenWeekdayNames() {
    assertFalse(RetryAfter.retryAfterOf("Xyz, 06 Nov 1994 08:49:37 GMT").isPresent());
    assertFalse(RetryAfter.retryAfterOf("Xyzday, 06-Nov-94 08:49:37 GMT").isPresent());
    assertFalse(RetryAfter.retryAfterOf("Xyz Nov  6 08:49:37 1994").isPresent());
  }

  @Test
  void twoRetryAfterHeadersGiveNoWait() throws Exception {
    String raw =
        "HTTP/1.1 429 Slow\r\nRetry-After: 5\r\nRetry-After: 7\r\nContent-Length: 0\r\n\r\n";
    try (LocalServer server = new LocalServer(LocalServer.reply(raw))) {
      BrasilInterfaceApiException error =
          assertThrows(
              BrasilInterfaceApiException.class,
              () -> Http.get(client(server.url(), TWO_SECONDS), "/x"));
      assertEquals(ApiErrorKind.RATE_LIMITED, error.getKind());
      assertFalse(error.getRetryAfter().isPresent());
    }
  }

  @Test
  void stalledBodyOf429IsDecidedByItsStatusAtOnce() throws Exception {
    LocalServer.Script stall =
        out -> {
          out.write(
              "HTTP/1.1 429 Slow\r\nRetry-After: 3\r\nContent-Length: 100\r\n\r\n"
                  .getBytes(StandardCharsets.UTF_8));
          out.flush();
          Thread.sleep(5_000);
        };
    try (LocalServer server = new LocalServer(stall)) {
      long started = System.nanoTime();
      BrasilInterfaceApiException error =
          assertThrows(
              BrasilInterfaceApiException.class,
              () -> Http.get(client(server.url(), TWO_SECONDS), "/x"));
      assertEquals(ApiErrorKind.RATE_LIMITED, error.getKind());
      assertEquals(Duration.ofSeconds(3), error.getRetryAfter().orElseThrow());
      assertTrue(Duration.ofNanos(System.nanoTime() - started).compareTo(TWO_SECONDS) < 0);
    }
  }

  @Test
  void stalledBodyOf500IsUpstreamAtOnceWithNoRetry() throws Exception {
    LocalServer.Script stall =
        out -> {
          out.write(
              "HTTP/1.1 500 Bad\r\nContent-Length: 100\r\n\r\n[".getBytes(StandardCharsets.UTF_8));
          out.flush();
          Thread.sleep(5_000);
        };
    try (LocalServer server = new LocalServer(stall)) {
      long started = System.nanoTime();
      assertKind(ApiErrorKind.UPSTREAM, () -> Http.get(client(server.url(), TWO_SECONDS), "/x"));
      assertTrue(Duration.ofNanos(System.nanoTime() - started).compareTo(TWO_SECONDS) < 0);
    }
  }

  @Test
  void endlessErrorBodyIsDroppedByClosingItsConnection() throws Exception {
    // The body of a 500 is never read, so the client closes the connection and the write fails.
    CountDownLatch closed = new CountDownLatch(1);
    byte[] chunk = new byte[64 * 1024];
    LocalServer.Script endless =
        out -> {
          out.write(
              "HTTP/1.1 500 Bad\r\nContent-Length: 1000000000\r\n\r\n"
                  .getBytes(StandardCharsets.UTF_8));
          try {
            for (int i = 0; i < 4096; i++) {
              out.write(chunk);
            }
          } catch (IOException e) {
            closed.countDown();
          }
        };
    try (LocalServer server = new LocalServer(endless)) {
      assertKind(ApiErrorKind.UPSTREAM, () -> Http.get(client(server.url(), TWO_SECONDS), "/x"));
      assertTrue(closed.await(5, TimeUnit.SECONDS));
    }
  }

  @Test
  void chunkedBodyWithoutItsLastChunkIsNetworkAfterRetries() throws Exception {
    String raw = "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n2\r\n[]\r\n";
    try (LocalServer server =
        new LocalServer(LocalServer.reply(raw), LocalServer.reply(raw), LocalServer.reply(raw))) {
      assertKind(ApiErrorKind.NETWORK, () -> Http.get(client(server.url(), TWO_SECONDS), "/x"));
    }
  }

  @Test
  void byteOrderMarkIsKeptAsTheFirstCharacter() throws Exception {
    String raw = "HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\n\uFEFF[]";
    try (LocalServer server = new LocalServer(LocalServer.reply(raw))) {
      assertEquals('\uFEFF', Http.get(client(server.url(), TWO_SECONDS), "/x").text().charAt(0));
    }
  }

  @Test
  void retriesWaitOneSecondThenTwoBeforeEachAttempt() throws Exception {
    String busy = "HTTP/1.1 503 Busy\r\nContent-Length: 0\r\n\r\n";
    List<Long> arrivals = new CopyOnWriteArrayList<>();
    LocalServer.Script busyAt =
        out -> {
          arrivals.add(System.nanoTime());
          LocalServer.reply(busy).run(out);
        };
    try (LocalServer server = new LocalServer(busyAt, busyAt, busyAt)) {
      assertKind(ApiErrorKind.UPSTREAM, () -> Http.get(client(server.url(), TWO_SECONDS), "/x"));
    }
    // The waits are 1 s and 2 s; the bounds leave 100 ms of slack for the scheduler.
    assertEquals(3, arrivals.size());
    assertTrue(Duration.ofNanos(arrivals.get(1) - arrivals.get(0)).toMillis() >= 900);
    assertTrue(Duration.ofNanos(arrivals.get(2) - arrivals.get(1)).toMillis() >= 1900);
  }

  @Test
  void retryAfterDateInYearOneIsInThePast() throws Exception {
    String raw =
        "HTTP/1.1 429 Slow\r\nRetry-After: Mon, 01 Jan 0001 00:00:00 GMT\r\n"
            + "Content-Length: 0\r\n\r\n";
    try (LocalServer server = new LocalServer(LocalServer.reply(raw))) {
      BrasilInterfaceApiException error =
          assertThrows(
              BrasilInterfaceApiException.class,
              () -> Http.get(client(server.url(), TWO_SECONDS), "/x"));
      assertEquals(Duration.ZERO, error.getRetryAfter().orElseThrow());
    }
  }

  @Test
  void twoDigitYearFiftyYearsAheadIsStillThisCentury() throws Exception {
    // A two-digit year is read as this century up to 50 years ahead, and 50 exactly is included.
    int year = (LocalDate.now(ZoneOffset.UTC).getYear() + 50) % 100;
    String raw =
        "HTTP/1.1 429 Slow\r\nRetry-After: Monday, 06-Nov-"
            + String.format(Locale.ROOT, "%02d", year)
            + " 08:49:37 GMT\r\nContent-Length: 0\r\n\r\n";
    try (LocalServer server = new LocalServer(LocalServer.reply(raw))) {
      BrasilInterfaceApiException error =
          assertThrows(
              BrasilInterfaceApiException.class,
              () -> Http.get(client(server.url(), TWO_SECONDS), "/x"));
      Duration wait = error.getRetryAfter().orElseThrow();
      assertTrue(wait.compareTo(Duration.ofDays(49 * 365L)) > 0, () -> "retry after " + wait);
    }
  }

  @Test
  void bodyOverTheLimitIsNotReadToTheEnd() throws Exception {
    // The client reads at most the limit plus one byte, then closes: the server's write fails.
    int size = 48 * 1024 * 1024;
    CountDownLatch cut = new CountDownLatch(1);
    LocalServer.Script big =
        out -> {
          out.write(
              ("HTTP/1.1 200 OK\r\nContent-Length: " + size + "\r\n\r\n")
                  .getBytes(StandardCharsets.US_ASCII));
          try {
            out.write(new byte[size]);
          } catch (IOException e) {
            cut.countDown();
          }
        };
    try (LocalServer server = new LocalServer(big)) {
      assertKind(ApiErrorKind.UPSTREAM, () -> Http.get(client(server.url(), TWO_SECONDS), "/x"));
      assertTrue(cut.await(5, TimeUnit.SECONDS));
    }
  }
}
