package br.com.brasilinterface.apis;

import static br.com.brasilinterface.apis.ReceivedInvoiceCases.COMPANY;
import static br.com.brasilinterface.apis.ReceivedInvoiceCases.MIDDLE;
import static br.com.brasilinterface.apis.ReceivedInvoiceCases.ROOT;
import static br.com.brasilinterface.apis.ReceivedInvoiceCases.SERVER_ROOT;

import java.net.http.HttpClient;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyStore;
import java.security.Provider;
import java.security.Security;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.concurrent.atomic.AtomicReference;
import javax.net.ssl.KeyManager;
import javax.net.ssl.ManagerFactoryParameters;
import javax.net.ssl.SSLContext;
import javax.net.ssl.TrustManager;
import javax.net.ssl.TrustManagerFactorySpi;

/**
 * A program that sends two requests to a fake server with the asked certificate: one with the
 * client that a call without {@code serverCaPem} makes, and one with the shared client, which uses
 * the settings of the program. Prints the outcome of each, and how many requests the server had by
 * then. {@link ReceivedInvoiceServerCheckTest} runs it in a process of its own.
 */
final class ReceivedInvoiceServerCheckProgram {
  private static final TrustManager[] ALL = {
    new ReceivedInvoiceServer.Naming(SERVER_ROOT.certificate())
  };

  private ReceivedInvoiceServerCheckProgram() {}

  /** A factory whose trust managers take every certificate of every host. */
  private static final class TrustsAllFactory extends TrustManagerFactorySpi {
    @Override
    protected void engineInit(KeyStore store) {
      // needs none
    }

    @Override
    protected void engineInit(ManagerFactoryParameters parameters) {
      // needs none
    }

    @Override
    protected TrustManager[] engineGetTrustManagers() {
      return ALL;
    }
  }

  /** The provider of the algorithm {@code TrustAll}. */
  private static final class TrustsAllProvider extends Provider {
    private static final long serialVersionUID = 1L;

    TrustsAllProvider() {
      super("Invented", "1", "takes every certificate");
      putService(
          new Service(
              this,
              "TrustManagerFactory",
              "TrustAll",
              TrustsAllFactory.class.getName(),
              List.of(),
              Map.of()) {
            @Override
            public Object newInstance(Object parameter) {
              return new TrustsAllFactory();
            }
          });
    }
  }

  /** The certificates that this process trusts, in the file that the test named. */
  private static void trust(Issued root) throws Exception {
    KeyStore store = KeyStore.getInstance("PKCS12");
    store.load(null, null);
    store.setCertificateEntry("root", root.certificate());
    try (var out = Files.newOutputStream(Path.of(System.getProperty("javax.net.ssl.trustStore")))) {
      store.store(out, "invented".toCharArray());
    }
  }

  /** The TLS of a call to the real address. That call gets a canned reply: nothing is sent. */
  private static SSLContext tlsOfCall() {
    AtomicReference<SSLContext> made = new AtomicReference<>();
    var empty = ReceivedInvoiceCases.textOf(Map.of("text", "empty"));
    try (var fake = new DefaultHostTest.Canned(empty)) {
      ReceivedInvoiceTls.connector =
          context -> {
            made.set(context);
            return fake;
          };
      ReceivedInvoice.listSince(
          ListSinceRequest.builder()
              .certificatePem(COMPANY.certificatePem() + MIDDLE.certificatePem())
              .privateKeyPem(COMPANY.keyPem())
              .taxId("12ABC34501DE35")
              .build());
    }
    return Objects.requireNonNull(made.get());
  }

  /** The status of the reply, or the kind of the error. */
  private static String outcome(HttpClient via, String address) {
    var options = ClientOptions.builder().baseUrl(address).build();
    var send = new Http.Send("/", new Http.Form("", Map.of(), true), Http.MEBIBYTE);
    try {
      return String.valueOf(Http.request(via, Http.clientOf("fn", "", options), send).status());
    } catch (BrasilInterfaceApiException e) {
      return e.getKind().name();
    }
  }

  /**
   * The arguments: {@code trust-all}, {@code trust-algorithm} or {@code none}, then the
   * certificate.
   */
  public static void main(String[] args) throws Exception {
    trust(SERVER_ROOT);
    if ("trust-algorithm".equals(args[0])) {
      Security.addProvider(new TrustsAllProvider());
      Security.setProperty("ssl.TrustManagerFactory.algorithm", "TrustAll");
    }
    // It has the certificate of the company, so that only the check of the server can stop it.
    var own =
        new ReceivedInvoiceTls.OnePair(
            List.of(COMPANY.certificate(), MIDDLE.certificate()), COMPANY.keys().getPrivate());
    SSLContext program = SSLContext.getInstance("TLS");
    program.init(new KeyManager[] {own}, "trust-all".equals(args[0]) ? ALL : null, null);
    SSLContext.setDefault(program);
    Issued shown =
        switch (args[1]) {
          case "untrusted" -> Issued.root("Other CA").server(127, 0, 0, 1);
          case "other-host" -> SERVER_ROOT.server(127, 0, 0, 2);
          default -> SERVER_ROOT.server(127, 0, 0, 1);
        };
    try (var server = new ReceivedInvoiceServer(shown, ROOT.certificate());
        var via = ReceivedInvoiceTls.clientOf(tlsOfCall())) {
      server.serve(200, Map.of(), "");
      String checked = outcome(via, server.baseUrl()) + " " + server.seen.size();
      String shared = outcome(SharedClient.transport, server.baseUrl()) + " " + server.seen.size();
      System.out.println(checked + " " + shared);
    }
  }
}
