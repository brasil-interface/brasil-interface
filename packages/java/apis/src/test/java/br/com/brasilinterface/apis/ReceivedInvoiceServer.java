package br.com.brasilinterface.apis;

import java.io.BufferedInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.io.UncheckedIOException;
import java.net.InetAddress;
import java.net.Socket;
import java.net.SocketTimeoutException;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.KeyStore;
import java.security.cert.Certificate;
import java.security.cert.CertificateException;
import java.security.cert.X509Certificate;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.TreeMap;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;
import javax.net.ssl.KeyManagerFactory;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLEngine;
import javax.net.ssl.SSLServerSocket;
import javax.net.ssl.SSLSocket;
import javax.net.ssl.TrustManager;
import javax.net.ssl.TrustManagerFactory;
import javax.net.ssl.X509ExtendedTrustManager;

/** An invented tax authority: HTTPS on this computer, for one company root. */
final class ReceivedInvoiceServer implements AutoCloseable {
  /** One request that came, with the certificates that came with it. */
  record Seen(
      String method,
      String path,
      Map<String, String> headers,
      String body,
      List<Certificate> client) {}

  /** Writes a whole reply. */
  interface Reply {
    void write(OutputStream out) throws IOException;
  }

  private final SSLServerSocket socket;
  private final AtomicBoolean late = new AtomicBoolean();
  final List<Seen> seen = new CopyOnWriteArrayList<>();
  final AtomicInteger stopped = new AtomicInteger();
  final AtomicReference<Reply> reply = new AtomicReference<>(out -> {});

  /** A server that takes only the certificates under a root. */
  ReceivedInvoiceServer(Issued own, X509Certificate root) throws Exception {
    this(own, trustIn(root));
  }

  ReceivedInvoiceServer(Issued own, TrustManager... trust) throws Exception {
    KeyStore store = KeyStore.getInstance("JKS");
    store.load(null, null);
    store.setKeyEntry(
        "own", own.keys().getPrivate(), new char[0], new Certificate[] {own.certificate()});
    KeyManagerFactory keys = KeyManagerFactory.getInstance("PKIX");
    keys.init(store, new char[0]);
    SSLContext context = SSLContext.getInstance("TLS");
    context.init(keys.getKeyManagers(), trust, null);
    socket =
        (SSLServerSocket)
            context
                .getServerSocketFactory()
                .createServerSocket(0, 50, InetAddress.getLoopbackAddress());
    socket.setNeedClientAuth(true);
    Thread.ofVirtual().start(this::accept);
  }

  private static TrustManager[] trustIn(X509Certificate root)
      throws GeneralSecurityException, IOException {
    KeyStore store = KeyStore.getInstance("JKS");
    store.load(null, null);
    store.setCertificateEntry("root", root);
    TrustManagerFactory factory = TrustManagerFactory.getInstance("PKIX");
    factory.init(store);
    return factory.getTrustManagers();
  }

  /** Takes any client certificate, and tells the client that it wants one under this authority. */
  static final class Naming extends X509ExtendedTrustManager {
    private final X509Certificate authority;

    Naming(X509Certificate authority) {
      this.authority = authority;
    }

    @Override
    public X509Certificate[] getAcceptedIssuers() {
      return new X509Certificate[] {authority};
    }

    @Override
    public void checkClientTrusted(X509Certificate[] chain, String type) {
      // Any will do.
    }

    @Override
    public void checkClientTrusted(X509Certificate[] chain, String type, Socket socket) {
      // Any will do.
    }

    @Override
    public void checkClientTrusted(X509Certificate[] chain, String type, SSLEngine engine) {
      // Any will do.
    }

    @Override
    public void checkServerTrusted(X509Certificate[] chain, String type)
        throws CertificateException {
      throw new CertificateException("this is for a server");
    }

    @Override
    public void checkServerTrusted(X509Certificate[] chain, String type, Socket socket)
        throws CertificateException {
      throw new CertificateException("this is for a server");
    }

    @Override
    public void checkServerTrusted(X509Certificate[] chain, String type, SSLEngine engine)
        throws CertificateException {
      throw new CertificateException("this is for a server");
    }
  }

  String baseUrl() {
    return "https://127.0.0.1:" + socket.getLocalPort() + "/";
  }

  /** Gives this status, these headers and this body to every request. */
  void serve(int status, Map<String, String> headers, String body) {
    byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
    StringBuilder head = new StringBuilder("HTTP/1.1 " + status + " X\r\n");
    headers.forEach((name, value) -> head.append(name + ": " + value + "\r\n"));
    // A 204 has no body and no length (RFC 9110, 8.6).
    head.append(status == 204 ? "\r\n" : "content-length: " + bytes.length + "\r\n\r\n");
    reply.set(
        out -> {
          out.write(head.toString().getBytes(StandardCharsets.UTF_8));
          out.write(status == 204 ? new byte[0] : bytes);
        });
  }

  /** Asks for the certificate only after the request, with TLS 1.2. */
  void asksLate() {
    late.set(true);
  }

  private static void renegotiate(SSLSocket client) throws IOException {
    client.getSession().invalidate();
    client.setNeedClientAuth(true);
    client.startHandshake();
    client.setSoTimeout(500);
    try {
      client.getInputStream().read(); // the handshake goes on in a read, which gets no more
    } catch (SocketTimeoutException e) {
      client.setSoTimeout(0);
    }
  }

  private void accept() {
    while (!socket.isClosed()) {
      try {
        start((SSLSocket) socket.accept());
      } catch (IOException e) {
        return; // closed
      }
    }
  }

  private void start(SSLSocket client) {
    Thread.ofVirtual().start(() -> answer(client));
  }

  private void answer(SSLSocket client) {
    try (client) {
      client.setTcpNoDelay(true); // else each reply waits 40 ms for the client
      if (late.get()) { // not on the server socket: accept() reads its settings before it waits
        client.setNeedClientAuth(false);
        client.setEnabledProtocols(new String[] {"TLSv1.2"});
      }
      answer(client, new BufferedInputStream(client.getInputStream()));
    } catch (IOException e) {
      stopped.incrementAndGet(); // many tests cut the connection
    }
  }

  private void answer(SSLSocket client, InputStream in) throws IOException {
    String[] first = line(in).split(" ", -1);
    Map<String, String> headers = new TreeMap<>();
    for (String line = line(in); !line.isEmpty(); line = line(in)) {
      int colon = line.indexOf(':');
      headers.put(
          line.substring(0, colon).toLowerCase(Locale.ROOT), line.substring(colon + 1).strip());
    }
    String body =
        new String(
            in.readNBytes(Integer.parseInt(headers.get("content-length"))), StandardCharsets.UTF_8);
    if (!client.getNeedClientAuth()) {
      renegotiate(client);
    }
    seen.add(
        new Seen(
            first[0], first[1], headers, body, List.of(client.getSession().getPeerCertificates())));
    Objects.requireNonNull(reply.get()).write(client.getOutputStream());
    client.getOutputStream().flush();
  }

  private static String line(InputStream in) throws IOException {
    ByteArrayOutputStream out = new ByteArrayOutputStream();
    for (int next = in.read(); next != '\n'; next = in.read()) {
      if (next < 0) {
        throw new IOException("the client left");
      }
      out.write(next);
    }
    return out.toString(StandardCharsets.UTF_8).stripTrailing();
  }

  @Override
  public void close() {
    try {
      socket.close();
    } catch (IOException e) {
      throw new UncheckedIOException(e);
    }
  }
}
