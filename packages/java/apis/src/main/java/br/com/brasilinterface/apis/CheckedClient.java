package br.com.brasilinterface.apis;

import java.net.http.HttpClient;
import java.security.GeneralSecurityException;
import java.security.KeyStore;
import java.security.KeyStoreException;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLParameters;
import javax.net.ssl.TrustManager;
import javax.net.ssl.TrustManagerFactory;

/**
 * The HTTP client of the requests that carry a secret. It always checks the certificate and the
 * name of the server (govbr.R5). The default of java.net.http takes the TLS of the program, and a
 * program can turn that check off with {@code SSLContext.setDefault} or a system property.
 */
final class CheckedClient {
  static final HttpClient SHARED = create("TLS");

  private CheckedClient() {}

  static HttpClient create(String protocol) {
    SSLParameters parameters = new SSLParameters();
    parameters.setProtocols(new String[] {"TLSv1.3", "TLSv1.2"});
    // Said here, the name is checked even with jdk.internal.httpclient.disableHostnameVerification.
    parameters.setEndpointIdentificationAlgorithm("HTTPS");
    try {
      SSLContext context = SSLContext.getInstance(protocol);
      context.init(null, platformTrust(), null);
      return HttpClient.newBuilder()
          .version(HttpClient.Version.HTTP_1_1)
          .followRedirects(HttpClient.Redirect.NEVER)
          .sslContext(context)
          .sslParameters(parameters)
          .build();
    } catch (GeneralSecurityException e) {
      throw new IllegalStateException(e);
    }
  }

  /** The authorities of the platform. */
  private static TrustManager[] platformTrust() throws GeneralSecurityException {
    // Named, because a program can change the default with ssl.TrustManagerFactory.algorithm.
    TrustManagerFactory trust = TrustManagerFactory.getInstance("PKIX");
    try {
      trust.init((KeyStore) null);
    } catch (KeyStoreException e) {
      // The file of javax.net.ssl.trustStore cannot be read. An empty list trusts no server, so
      // each login fails as a network error.
      return new TrustManager[0];
    }
    return trust.getTrustManagers();
  }
}
