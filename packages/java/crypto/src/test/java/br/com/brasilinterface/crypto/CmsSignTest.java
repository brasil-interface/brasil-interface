package br.com.brasilinterface.crypto;

import static org.junit.jupiter.api.Assertions.*;

import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import org.junit.jupiter.api.Test;

final class CmsSignTest {
  static byte[][] makeTestPfx(int bits, String password, String... options) throws Exception {
    return makeTestPfx(List.of(), bits, password, options);
  }

  static byte[][] makeTestPfx(List<String> certificateOptions, int bits, String password, String... options)
      throws Exception {
    Path dir = Files.createTempDirectory("java-cms-");
    try {
      Path key = dir.resolve("k.pem");
      Path crt = dir.resolve("c.pem");
      Path pfx = dir.resolve("a1.p12");
      List<String> request = new ArrayList<>(List.of("openssl", "req", "-x509", "-newkey", "rsa:" + bits, "-nodes",
          "-keyout", key.toString(), "-out", crt.toString(),
          "-subj", "/CN=TEST-ONLY A1 Signer", "-days", "365",
          "-set_serial", "0x1234",
          "-addext", "basicConstraints=critical,CA:FALSE",
          "-addext", "keyUsage=critical,digitalSignature,nonRepudiation"));
      request.addAll(certificateOptions);
      run(request.toArray(String[]::new));
      List<String> export = new ArrayList<>(List.of("openssl", "pkcs12", "-export",
          "-inkey", key.toString(), "-in", crt.toString(),
          "-out", pfx.toString(), "-passout", "pass:" + password));
      export.addAll(List.of(options));
      run(export.toArray(String[]::new));
      return new byte[][] {Files.readAllBytes(pfx), Files.readAllBytes(crt)};
    } finally {
      try (var walk = Files.walk(dir)) {
        walk.sorted((a, b) -> b.compareTo(a)).forEach(p -> p.toFile().delete());
      }
    }
  }

  private static int runCode(String... cmd) throws Exception {
    return new ProcessBuilder(cmd).redirectErrorStream(true).start().waitFor();
  }

  private static void run(String... cmd) throws Exception {
    int code = runCode(cmd);
    if (code != 0) throw new IllegalStateException("cmd failed: " + code);
  }

  @Test
  void signAndVerifyWithOpenssl() throws Exception {
    byte[][] pair = makeTestPfx(2048, "test-only-pass");
    byte[] content = "TEST-ONLY document payload for detached CMS signing".getBytes(StandardCharsets.UTF_8);
    CmsSign.Signature sig = CmsSign.sign(new CmsSign.Input(content, pair[0], "test-only-pass"));
    assertEquals("cms_detached_der", sig.format());
    assertEquals("SHA-256", sig.hashAlgorithm());
    assertEquals("CN=TEST-ONLY A1 Signer", sig.signerSubject());
    assertEquals("1234", sig.signerSerialNumber());

    Path dir = Files.createTempDirectory("java-cms-ver-");
    try {
      Path doc = dir.resolve("doc.bin");
      Path p7s = dir.resolve("sig.p7s");
      Path ca = dir.resolve("ca.pem");
      Path out = dir.resolve("out.bin");
      Files.write(doc, content);
      Files.write(p7s, sig.signature());
      Files.write(ca, pair[1]);
      assertEquals(0, runCode("openssl", "cms", "-verify", "-binary", "-inform", "DER",
          "-in", p7s.toString(), "-content", doc.toString(),
          "-CAfile", ca.toString(), "-no_check_time", "-out", out.toString()));

      Files.write(doc, "TAMPERED".getBytes(StandardCharsets.UTF_8));
      assertNotEquals(0, runCode("openssl", "cms", "-verify", "-binary", "-inform", "DER",
          "-in", p7s.toString(), "-content", doc.toString(),
          "-CAfile", ca.toString(), "-no_check_time", "-out", out.toString()));
    } finally {
      try (var walk = Files.walk(dir)) {
        walk.sorted((a, b) -> b.compareTo(a)).forEach(p -> p.toFile().delete());
      }
    }
  }

  @Test
  void refusesTheOldPkcs5Encryption() throws Exception {
    for (String password : List.of("", "test-only-pass")) {
      byte[][] pair = makeTestPfx(2048, password,
          "-legacy", "-keypbe", "PBE-SHA1-DES", "-certpbe", "PBE-SHA1-DES");
      BrasilInterfaceCryptoException err = assertThrows(BrasilInterfaceCryptoException.class,
          () -> CmsSign.sign(new CmsSign.Input(new byte[] {1, 2}, pair[0], password)));
      assertEquals(BrasilInterfaceCryptoException.ErrorKind.INVALID_INPUT, err.getKind());
      assertEquals("cmsSign.R2", err.getRule());
    }
  }

  @Test
  void rejectsBadInputsWithoutLeakingPassword() throws Exception {
    byte[][] pair = makeTestPfx(2048, "test-only-pass");
    String secret = "super-secret-wrong-pass-999";
    BrasilInterfaceCryptoException err = assertThrows(BrasilInterfaceCryptoException.class,
        () -> CmsSign.sign(new CmsSign.Input(new byte[] {1, 2}, pair[0], secret)));
    assertEquals(BrasilInterfaceCryptoException.ErrorKind.INVALID_INPUT, err.getKind());
    assertEquals("cmsSign.R2", err.getRule());
    assertFalse(err.getMessage().contains(secret));

    BrasilInterfaceCryptoException errHash = assertThrows(BrasilInterfaceCryptoException.class,
        () -> CmsSign.sign(new CmsSign.Input(new byte[] {1, 2}, pair[0], "test-only-pass", "SHA-1")));
    assertEquals(BrasilInterfaceCryptoException.ErrorKind.INVALID_ARGUMENT, errHash.getKind());
    assertEquals("cmsSign.R4", errHash.getRule());

    byte[][] weak = makeTestPfx(1024, "test-only-pass");
    BrasilInterfaceCryptoException errWeak = assertThrows(BrasilInterfaceCryptoException.class,
        () -> CmsSign.sign(new CmsSign.Input(new byte[] {1, 2}, weak[0], "test-only-pass")));
    assertEquals(BrasilInterfaceCryptoException.ErrorKind.INVALID_INPUT, errWeak.getKind());
    assertEquals("cmsSign.R3", errWeak.getRule());
  }

  /** A certificate next to the one of the signer. The key is made here, so that none is saved. */
  @Test
  void refusesAFileWithARelativeCrlName() throws Exception {
    assertTrue(CmsSign.sign(new CmsSign.Input(new byte[] {1, 2}, pfxWith("crl_full_urls"), "pw")).signature().length > 0);
    byte[] hostile = pfxWith("crl_relative_name");
    BrasilInterfaceCryptoException err = assertThrows(BrasilInterfaceCryptoException.class,
        () -> CmsSign.sign(new CmsSign.Input(new byte[] {1, 2}, hostile, "pw")));
    assertEquals(BrasilInterfaceCryptoException.ErrorKind.INVALID_INPUT, err.getKind());
    assertEquals("cmsSign.R2", err.getRule());
  }

  /** In a program of its own: an overflow can break a class until the program ends. */
  @Test
  void aSmallStackIsEnoughForDeepNesting() throws Exception {
    Process java = new ProcessBuilder(
        Path.of(System.getProperty("java.home"), "bin", "java").toString(), "-Xint",
        "-cp", System.getProperty("java.class.path"), SmallStack.class.getName())
        .redirectErrorStream(true).start();
    String out = new String(java.getInputStream().readAllBytes(), StandardCharsets.UTF_8);
    assertEquals("INVALID_INPUT ".repeat(4) + "cms_detached_der", out.strip());
  }

  static final class SmallStack {
    public static void main(String[] args) throws Exception {
      List<byte[]> files = new ArrayList<>();
      for (int depth : new int[] {45, 50, 55, 62}) {
        // Each SEQUENCE has only the next one.
        StringBuilder points = new StringBuilder("crlDistributionPoints=DER:");
        for (int i = depth - 1; i >= 0; i--) points.append(String.format("30%02x", 2 * i));
        files.add(makeTestPfx(List.of("-addext", points.toString()), 2048, "pw")[0]);
      }
      files.add(makeTestPfx(2048, "pw")[0]);
      Thread thread = new Thread(null, () -> {
        for (byte[] pfx : files) {
          try {
            System.out.print(CmsSign.sign(new CmsSign.Input(new byte[] {1, 2}, pfx, "pw")).format() + " ");
          } catch (BrasilInterfaceCryptoException ex) {
            System.out.print(ex.getKind() + " ");
          } catch (Throwable ex) {
            System.out.print(ex + " ");
          }
        }
      }, "small stack", 128 * 1024);
      thread.start();
      thread.join();
    }
  }

  private static byte[] pfxWith(String name) throws Exception {
    Path other = Files.createTempFile("java-cms-", ".pem");
    try {
      for (var element : JsonParser.parseString(Files.readString(Path.of("../../../spec/cases/icpCertificate.json")))
          .getAsJsonObject().getAsJsonArray("cases")) {
        JsonObject tc = element.getAsJsonObject();
        if (tc.get("id").getAsString().equals("icpCertificate.inspect." + name)) {
          Files.writeString(other, tc.getAsJsonArray("args").get(0).getAsString());
        }
      }
      return makeTestPfx(2048, "pw", "-certfile", other.toString())[0];
    } finally {
      Files.delete(other);
    }
  }
}
