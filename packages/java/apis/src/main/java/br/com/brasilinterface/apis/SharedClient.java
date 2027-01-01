package br.com.brasilinterface.apis;

import java.net.http.HttpClient;

/**
 * The one client of every call with no secret. Apart from {@link Http}, because making it reads the
 * trust store of the program: when that fails, a login must still give its own error.
 */
final class SharedClient {
  /**
   * Tests that need the default host replace it, one at a time (see DefaultHostTest). It has no
   * connect timeout: the deadline in {@link Http#request} covers the connect.
   */
  static HttpClient transport =
      HttpClient.newBuilder()
          .version(HttpClient.Version.HTTP_1_1)
          .followRedirects(HttpClient.Redirect.NEVER)
          .build();

  private SharedClient() {}
}
