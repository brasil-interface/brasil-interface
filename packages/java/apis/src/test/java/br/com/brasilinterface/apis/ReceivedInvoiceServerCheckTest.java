package br.com.brasilinterface.apis;

import static org.junit.jupiter.api.Assertions.assertEquals;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Path;
import java.util.List;
import org.junit.jupiter.api.io.TempDir;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;

/**
 * A setting of the whole program, made for another purpose, does not turn off the check of the
 * server of the tax authority (receivedInvoice.R1).
 */
class ReceivedInvoiceServerCheckTest {
  /**
   * The outcome with the client of the call and the requests that came to the server, then the same
   * with the shared client, which uses the setting. The settings are global, so each case is a
   * process of its own.
   */
  @ParameterizedTest
  @CsvSource({
    "set-default, untrusted, false, NETWORK 0 200 1",
    "set-default, other-host, false, NETWORK 0 200 1",
    "trust-algorithm, untrusted, false, NETWORK 0 200 1",
    "trust-algorithm, other-host, false, NETWORK 0 200 1",
    "none, untrusted, true, NETWORK 0 NETWORK 0",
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
                    ReceivedInvoiceServerCheckProgram.class.getName(),
                    context,
                    certificate))
            .redirectError(ProcessBuilder.Redirect.INHERIT)
            .start();
    String out = new String(program.getInputStream().readAllBytes(), StandardCharsets.UTF_8);
    assertEquals(0, program.waitFor(), out);
    assertEquals(expected, out.trim());
  }
}
