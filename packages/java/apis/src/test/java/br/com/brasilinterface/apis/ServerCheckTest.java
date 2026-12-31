package br.com.brasilinterface.apis;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.junit.jupiter.api.parallel.Isolated;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;

/**
 * A setting of the whole program, made for another purpose, does not turn off the check of the
 * server in the login (govbr.R5). Isolated: one test replaces the shared client.
 */
@Isolated
class ServerCheckTest {
  /**
   * The outcome with the client of the login and the requests that came to the server, then the
   * same with the shared client, which uses the setting. The settings are global, so each case is a
   * process of its own.
   */
  @ParameterizedTest
  @CsvSource({
    "set-default, untrusted, false, NETWORK 0 200 1",
    "set-default, other-host, false, NETWORK 0 200 1",
    "trust-algorithm, untrusted, false, NETWORK 0 200 1",
    "trust-algorithm, other-host, false, NETWORK 0 200 1",
    "broken-store, good, false, NETWORK 0",
    "broken-store-set-default, good, false, NETWORK 0 200 1",
    "none, other-host, true, NETWORK 0 200 1",
    "none, good, false, 200 1 200 2",
  })
  void checksTheServerWhateverTheProgramSets(
      String context,
      String certificate,
      String nameCheckOff,
      String expected,
      @TempDir Path folder)
      throws IOException, InterruptedException {
    Process program =
        new ProcessBuilder(
                List.of(
                    Path.of(System.getProperty("java.home"), "bin", "java").toString(),
                    "-cp",
                    System.getProperty("java.class.path"),
                    "-Djavax.net.ssl.trustStore=" + folder.resolve("trusted.p12"),
                    "-Djavax.net.ssl.trustStorePassword=invented",
                    "-Djdk.internal.httpclient.disableHostnameVerification=" + nameCheckOff,
                    ServerCheckProgram.class.getName(),
                    context,
                    certificate))
            .redirectErrorStream(true)
            .start();
    String out = new String(program.getInputStream().readAllBytes(), StandardCharsets.UTF_8);
    assertEquals(0, program.waitFor(), out);
    assertEquals(expected, out.trim());
  }

  @Test
  void noRequestOfTheLoginUsesTheSharedClient() throws IOException {
    try (GovbrServer server = new GovbrServer();
        DefaultHostTest.Canned shared = new DefaultHostTest.Canned("{}").install()) {
      assertEquals(GovbrServer.PERSON, Govbr.exchangeCode(server.request().build()).sub());
      assertEquals(2, server.requests.size());
      assertEquals(List.of(), shared.uris);
    }
  }

  @Test
  void makesClientWithBrokenTrustStore(@TempDir Path folder) throws IOException {
    String name = "javax.net.ssl.trustStore";
    String before = System.getProperty(name);
    System.setProperty(name, Files.writeString(folder.resolve("broken"), "broken").toString());
    try {
      assertNotNull(CheckedClient.create("TLS"));
    } finally {
      if (before == null) {
        System.clearProperty(name);
      } else {
        System.setProperty(name, before);
      }
    }
  }

  @Test
  void refusesTlsThatThePlatformDoesNotHave() {
    assertThrows(IllegalStateException.class, () -> CheckedClient.create("invented"));
  }
}
