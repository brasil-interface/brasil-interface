package br.com.brasilinterface.apis;

import com.sun.net.httpserver.HttpsConfigurator;
import com.sun.net.httpserver.HttpsServer;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.net.http.HttpClient;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyStore;
import java.security.Provider;
import java.security.Security;
import java.security.cert.Certificate;
import java.security.cert.CertificateException;
import java.security.cert.X509Certificate;
import java.time.Duration;
import java.util.List;
import java.util.Map;
import java.util.concurrent.atomic.AtomicInteger;
import javax.net.ssl.KeyManagerFactory;
import javax.net.ssl.ManagerFactoryParameters;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLEngine;
import javax.net.ssl.TrustManager;
import javax.net.ssl.TrustManagerFactorySpi;
import javax.net.ssl.X509ExtendedTrustManager;

/**
 * A program that sends two requests to a server with the asked certificate: one with the client of
 * the login and one with the shared client. Prints the outcome of each, and how many requests the
 * server had by then. {@link ServerCheckTest} runs it in a process of its own.
 */
final class ServerCheckProgram {
  private ServerCheckProgram() {}

  /**
   * Takes one certificate, at any host and from any authority, as a program does for a test server
   * of its own.
   */
  static final class TakesOne extends X509ExtendedTrustManager {
    private final X509Certificate taken;

    TakesOne(X509Certificate taken) {
      this.taken = taken;
    }

    private void check(X509Certificate[] chain) throws CertificateException {
      if (!taken.equals(chain[0])) {
        throw new CertificateException("another certificate");
      }
    }

    @Override
    public void checkClientTrusted(X509Certificate[] chain, String type)
        throws CertificateException {
      check(chain);
    }

    @Override
    public void checkClientTrusted(X509Certificate[] chain, String type, Socket socket)
        throws CertificateException {
      check(chain);
    }

    @Override
    public void checkClientTrusted(X509Certificate[] chain, String type, SSLEngine engine)
        throws CertificateException {
      check(chain);
    }

    @Override
    public void checkServerTrusted(X509Certificate[] chain, String type)
        throws CertificateException {
      check(chain);
    }

    @Override
    public void checkServerTrusted(X509Certificate[] chain, String type, Socket socket)
        throws CertificateException {
      check(chain);
    }

    @Override
    public void checkServerTrusted(X509Certificate[] chain, String type, SSLEngine engine)
        throws CertificateException {
      check(chain);
    }

    @Override
    public X509Certificate[] getAcceptedIssuers() {
      return new X509Certificate[0];
    }
  }

  /** A factory that gives {@link TakesOne}. */
  private static final class TakesOneFactory extends TrustManagerFactorySpi {
    private final TrustManager[] managers;

    TakesOneFactory(X509Certificate taken) {
      managers = new TrustManager[] {new TakesOne(taken)};
    }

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
      return managers;
    }
  }

  /** The provider of the algorithm {@code TakesOne}. */
  static final class TakesOneProvider extends Provider {
    private static final long serialVersionUID = 1L;

    TakesOneProvider(X509Certificate taken) {
      super("Invented", "1", "takes one certificate");
      putService(
          new Service(
              this,
              "TrustManagerFactory",
              "TakesOne",
              TakesOneFactory.class.getName(),
              List.of(),
              Map.of()) {
            @Override
            public Object newInstance(Object parameter) {
              return new TakesOneFactory(taken);
            }
          });
    }
  }

  /** The TLS of a server. Its key stays in memory. */
  private static SSLContext serverTls(Issued shown) throws Exception {
    KeyStore store = KeyStore.getInstance("PKCS12");
    store.load(null, null);
    store.setKeyEntry(
        "server", shown.keys().getPrivate(), new char[0], new Certificate[] {shown.certificate()});
    KeyManagerFactory keys = KeyManagerFactory.getInstance("PKIX");
    keys.init(store, new char[0]);
    SSLContext context = SSLContext.getInstance("TLS");
    context.init(keys.getKeyManagers(), null, null);
    return context;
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

  /** The status of the reply, or the kind of the error. */
  private static String outcome(HttpClient via, Http.Client client) {
    try {
      return String.valueOf(
          Http.request(via, client, new Http.Send("/token", null, Http.MEBIBYTE)).status());
    } catch (BrasilInterfaceApiException e) {
      return e.getKind().name();
    }
  }

  /**
   * The arguments: {@code set-default}, {@code trust-algorithm}, {@code broken-store} (a trust
   * store that cannot be read), {@code broken-store-set-default} (both) or {@code none}, then the
   * certificate. With {@code broken-store} there is no shared client to ask.
   */
  public static void main(String[] args) throws Exception {
    Issued root = Issued.root("Invented CA");
    trust(root);
    Issued shown =
        switch (args[1]) {
          case "untrusted" -> Issued.root("Other CA").server(127, 0, 0, 1);
          case "other-host" -> root.server(127, 0, 0, 2);
          default -> root.server(127, 0, 0, 1);
        };
    if (args[0].startsWith("broken-store")) {
      Files.writeString(Path.of(System.getProperty("javax.net.ssl.trustStore")), "broken");
    }
    if (args[0].endsWith("set-default")) {
      SSLContext all = SSLContext.getInstance("TLS");
      all.init(null, new TrustManager[] {new TakesOne(shown.certificate())}, null);
      SSLContext.setDefault(all);
    }
    if ("trust-algorithm".equals(args[0])) {
      Security.addProvider(new TakesOneProvider(shown.certificate()));
      Security.setProperty("ssl.TrustManagerFactory.algorithm", "TakesOne");
    }
    AtomicInteger requests = new AtomicInteger();
    HttpsServer server =
        HttpsServer.create(new InetSocketAddress(InetAddress.getLoopbackAddress(), 0), 0);
    server.setHttpsConfigurator(new HttpsConfigurator(serverTls(shown)));
    server.createContext(
        "/",
        exchange -> {
          requests.incrementAndGet();
          exchange.sendResponseHeaders(200, -1);
          exchange.close();
        });
    server.start();
    Http.Client client =
        new Http.Client(
            "f",
            "https://127.0.0.1:" + server.getAddress().getPort(),
            Duration.ofSeconds(10),
            "invented");
    try {
      String checked = outcome(CheckedClient.SHARED, client) + " " + requests.get();
      if ("broken-store".equals(args[0])) {
        System.out.println(checked);
        return;
      }
      String shared = outcome(SharedClient.transport, client) + " " + requests.get();
      System.out.println(checked + " " + shared);
    } finally {
      server.stop(0); // else its thread keeps the process
    }
  }
}
