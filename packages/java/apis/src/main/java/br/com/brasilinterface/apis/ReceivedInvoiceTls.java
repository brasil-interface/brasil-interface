package br.com.brasilinterface.apis;

import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.net.Socket;
import java.net.http.HttpClient;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.KeyFactory;
import java.security.KeyStore;
import java.security.Principal;
import java.security.PrivateKey;
import java.security.Signature;
import java.security.cert.CertificateException;
import java.security.cert.CertificateFactory;
import java.security.cert.X509Certificate;
import java.security.spec.InvalidKeySpecException;
import java.security.spec.PKCS8EncodedKeySpec;
import java.util.ArrayList;
import java.util.Base64;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.concurrent.Callable;
import java.util.function.Function;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import javax.net.ssl.KeyManager;
import javax.net.ssl.KeyManagerFactory;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLEngine;
import javax.net.ssl.SSLParameters;
import javax.net.ssl.TrustManager;
import javax.net.ssl.TrustManagerFactory;
import javax.net.ssl.X509ExtendedKeyManager;
import org.jspecify.annotations.Nullable;

/** The company's certificate and key, and the TLS that shows them (receivedInvoice.R1, R2, R10). */
final class ReceivedInvoiceTls {
  private static final Pattern SPACES = Pattern.compile("[ \t\r\n]+");
  private static final Pattern BEGIN = Pattern.compile("-----BEGIN ");
  private static final Pattern BLOCK =
      Pattern.compile("-----BEGIN ([A-Z0-9 ]+)-----(.*?)-----END \\1-----", Pattern.DOTALL);
  private static final Set<Integer> VERSIONS = Set.of(1, 2, 3);
  // The kinds of key the TLS of the JDK can use, each with a signature that proves the pair.
  private static final Map<String, String> SIGNATURES =
      Map.of("RSA", "SHA256withRSA", "EC", "SHA256withECDSA", "EdDSA", "EdDSA");

  /** Makes the client of a call. Tests that must send nothing replace it, one at a time. */
  static Function<SSLContext, HttpClient> connector = ReceivedInvoiceTls::clientOf;

  private ReceivedInvoiceTls() {}

  /** What goes wrong in {@link #readOr} names this field and rule. */
  record Field(String fn, String name, String rule) {}

  /** What {@code read} gives, or the refusal alone: the error of the JDK may quote the text. */
  private static <T> T readOr(Field field, String what, Callable<T> read) {
    return attempt(read)
        .orElseThrow(
            () ->
                Http.invalidArgument(
                    field.fn(),
                    field.name(),
                    field.rule(),
                    field.fn() + ": " + field.name() + " " + what));
  }

  /** What {@code read} gives, or empty. A damaged certificate may give any kind of error. */
  private static <T> Optional<T> attempt(Callable<T> read) {
    try {
      return Optional.of(read.call());
    } catch (Exception e) {
      return Optional.empty();
    }
  }

  /** The bytes of each block of a label in a PEM text. At least one, or an error. */
  private static List<byte[]> bytesOf(String label, @Nullable String pem) throws IOException {
    String text = pem == null ? "" : pem;
    List<byte[]> found = new ArrayList<>();
    int blocks = 0;
    Matcher block = BLOCK.matcher(text);
    while (block.find()) {
      blocks++;
      if (label.equals(block.group(1))) {
        found.add(Base64.getDecoder().decode(SPACES.matcher(block.group(2)).replaceAll("")));
      }
    }
    if (found.isEmpty() || BEGIN.matcher(text).results().count() != blocks) {
      throw new IOException("no block, or one with no end");
    }
    return found;
  }

  /** The certificates of a PEM text, or {@code invalid_argument}. */
  static List<X509Certificate> certificatesOf(Field field, @Nullable String pem) {
    return readOr(
        field,
        "must be certificates in PEM",
        () -> {
          CertificateFactory factory = CertificateFactory.getInstance("X.509");
          List<X509Certificate> found = new ArrayList<>();
          for (byte[] each : bytesOf("CERTIFICATE", pem)) {
            X509Certificate certificate =
                (X509Certificate) factory.generateCertificate(new ByteArrayInputStream(each));
            // The JDK reads any number here.
            if (!VERSIONS.contains(certificate.getVersion())) {
              throw new CertificateException("a version that does not exist");
            }
            found.add(certificate);
          }
          return found;
        });
  }

  /**
   * The key, or {@code invalid_argument}. The JDK reads only PKCS 8, so for another key the message
   * says how to turn it into that.
   */
  static PrivateKey privateKeyOf(Field field, @Nullable String pem) {
    return readOr(
        field,
        "must be a PKCS 8 key in PEM (BEGIN PRIVATE KEY), not encrypted. To make one from another"
            + " key: openssl pkcs8 -topk8 -nocrypt -in key.pem -out key8.pem",
        () -> {
          PKCS8EncodedKeySpec encoded = new PKCS8EncodedKeySpec(bytesOf("PRIVATE KEY", pem).get(0));
          InvalidKeySpecException refusal = new InvalidKeySpecException();
          for (String algorithm : SIGNATURES.keySet()) {
            try {
              return KeyFactory.getInstance(algorithm).generatePrivate(encoded);
            } catch (InvalidKeySpecException e) {
              refusal = e; // a key of another kind
            }
          }
          throw refusal;
        });
  }

  /** Refuses a key that is not the one of the certificate: what it signs must verify. */
  static void requirePair(Field field, X509Certificate certificate, PrivateKey key) {
    readOr(
        field,
        "is not the key of certificatePem",
        () -> {
          byte[] text = "receivedInvoice".getBytes(StandardCharsets.US_ASCII);
          Signature signer = Signature.getInstance(SIGNATURES.get(key.getAlgorithm()));
          signer.initSign(key);
          signer.update(text);
          final byte[] signature = signer.sign();
          signer.initVerify(certificate.getPublicKey());
          signer.update(text);
          if (!signer.verify(signature)) {
            throw new GeneralSecurityException("another key");
          }
          return true;
        });
  }

  /**
   * The TLS of the company, or {@code invalid_argument} for a certificate that the TLS of the JDK
   * refuses. It always checks the server: against {@code roots} alone, or, when there are none,
   * against what the platform trusts. All of it stays in memory.
   */
  static SSLContext contextOf(
      Field field, List<X509Certificate> chain, PrivateKey key, List<X509Certificate> roots) {
    return readOr(
        field,
        "has a certificate that the TLS refuses",
        () -> {
          // Not PKCS12: that one refuses a chain that is out of order (receivedInvoice.R2).
          KeyStore own = KeyStore.getInstance("JKS");
          own.load(null, null);
          own.setKeyEntry("company", key, new char[0], chain.toArray(X509Certificate[]::new));
          KeyManagerFactory keys = KeyManagerFactory.getInstance("PKIX");
          keys.init(own, new char[0]);
          X509ExtendedKeyManager platform = (X509ExtendedKeyManager) keys.getKeyManagers()[0];
          // The JDK gives no name when the certificate is too weak for its rules.
          if (platform.chooseEngineClientAlias(new String[] {key.getAlgorithm()}, null, null)
              == null) {
            throw new GeneralSecurityException("a weak certificate");
          }
          SSLContext context = SSLContext.getInstance("TLS");
          context.init(
              new KeyManager[] {new OnePair(chain, key)},
              roots.isEmpty() ? platformTrust() : trustIn(trusted(roots)),
              null);
          return context;
        });
  }

  /** A store of these roots alone. */
  private static KeyStore trusted(List<X509Certificate> roots)
      throws GeneralSecurityException, IOException {
    KeyStore store = KeyStore.getInstance("PKCS12");
    store.load(null, null);
    for (int i = 0; i < roots.size(); i++) {
      store.setCertificateEntry("root" + i, roots.get(i));
    }
    return store;
  }

  /** The trust in the authorities of a store. Null takes the authorities of the platform. */
  private static TrustManager[] trustIn(@Nullable KeyStore store) throws GeneralSecurityException {
    // Named, because a program can change the default with ssl.TrustManagerFactory.algorithm.
    TrustManagerFactory trust = TrustManagerFactory.getInstance("PKIX");
    trust.init(store);
    return trust.getTrustManagers();
  }

  /** The trust of the platform. When its file is damaged, no server is trusted: network. */
  private static TrustManager[] platformTrust() {
    try {
      return trustIn(null);
    } catch (GeneralSecurityException e) {
      return new TrustManager[0]; // not null, which takes the default of the program
    }
  }

  /** The client of one call: straight to the address, with no redirect. */
  static HttpClient clientOf(SSLContext context) {
    SSLParameters parameters = new SSLParameters();
    parameters.setProtocols(new String[] {"TLSv1.3", "TLSv1.2"});
    // Said here, the name of the server is checked even with the system property that turns it off.
    parameters.setEndpointIdentificationAlgorithm("HTTPS");
    return HttpClient.newBuilder()
        .version(HttpClient.Version.HTTP_1_1)
        .followRedirects(HttpClient.Redirect.NEVER)
        .proxy(HttpClient.Builder.NO_PROXY)
        .sslContext(context)
        .sslParameters(parameters)
        .build();
  }

  /**
   * Always shows the one certificate. The key manager of the JDK shows none when the server names
   * authorities that are not in the chain, and the server then refuses with no reason.
   */
  static final class OnePair extends X509ExtendedKeyManager {
    private static final String NAME = "company";

    private final List<X509Certificate> chain;
    private final PrivateKey key;

    OnePair(List<X509Certificate> chain, PrivateKey key) {
      this.chain = chain;
      this.key = key;
    }

    @Override
    public String chooseEngineClientAlias(
        String[] keyTypes, Principal @Nullable [] issuers, @Nullable SSLEngine engine) {
      return NAME;
    }

    @Override
    public String chooseClientAlias(
        String[] keyTypes, Principal @Nullable [] issuers, @Nullable Socket socket) {
      return NAME;
    }

    @Override
    public String[] getClientAliases(String keyType, Principal @Nullable [] issuers) {
      return new String[] {NAME};
    }

    @Override
    public X509Certificate[] getCertificateChain(String alias) {
      return chain.toArray(X509Certificate[]::new);
    }

    @Override
    public PrivateKey getPrivateKey(String alias) {
      return key;
    }

    @Override
    public String[] getServerAliases(String keyType, Principal @Nullable [] issuers) {
      return new String[0]; // it is never a server
    }

    @Override
    public @Nullable String chooseServerAlias(
        String keyType, Principal @Nullable [] issuers, @Nullable Socket socket) {
      return null;
    }
  }
}
