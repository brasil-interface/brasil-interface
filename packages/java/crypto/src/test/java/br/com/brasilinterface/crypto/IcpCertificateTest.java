package br.com.brasilinterface.crypto;

import static org.junit.jupiter.api.Assertions.*;

import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.ArrayList;
import java.util.Base64;
import java.util.Collections;
import java.util.List;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

final class IcpCertificateTest {
  private static String[] makeChain(String notBefore, String notAfter, String ku, String eku, String oid, String val)
      throws Exception {
    Path dir = Files.createTempDirectory("java-icp-");
    try {
      Path caKey = dir.resolve("ca.key");
      Path caCrt = dir.resolve("ca.crt");
      Path leafKey = dir.resolve("leaf.key");
      Path leafCsr = dir.resolve("leaf.csr");
      Path leafCrt = dir.resolve("leaf.crt");
      Path extCfg = dir.resolve("ext.cnf");

      run("openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes",
          "-keyout", caKey.toString(), "-out", caCrt.toString(),
          "-subj", "/CN=TEST-ONLY ICP-Brasil Root", "-days", "3650");
      run("openssl", "req", "-newkey", "rsa:2048", "-nodes",
          "-keyout", leafKey.toString(), "-out", leafCsr.toString(),
          "-subj", "/CN=TEST-ONLY Holder");

      StringBuilder sb = new StringBuilder();
      sb.append("keyUsage = critical, ").append(ku).append("\n");
      if (eku != null) sb.append("extendedKeyUsage = ").append(eku).append("\n");
      if (oid != null && val != null) sb.append("subjectAltName = otherName:").append(oid).append(";UTF8:").append(val).append("\n");
      Files.writeString(extCfg, sb.toString());

      run("openssl", "x509", "-req", "-in", leafCsr.toString(), "-CA", caCrt.toString(), "-CAkey", caKey.toString(),
          "-CAcreateserial", "-out", leafCrt.toString(), "-extfile", extCfg.toString(),
          "-not_before", notBefore, "-not_after", notAfter);

      return new String[] {Files.readString(caCrt), Files.readString(leafCrt)};
    } finally {
      try (var walk = Files.walk(dir)) {
        walk.sorted((a, b) -> b.compareTo(a)).forEach(p -> p.toFile().delete());
      }
    }
  }

  private static void run(String... cmd) throws Exception {
    Process p = new ProcessBuilder(cmd).redirectErrorStream(true).start();
    int code = p.waitFor();
    if (code != 0) throw new IllegalStateException("cmd failed: " + code);
  }

  @Test
  void validECpf() throws Exception {
    String[] chain = makeChain("20250101000000Z", "20280101000000Z", "digitalSignature", "clientAuth",
        "2.16.76.1.3.1", "010119901234567890900000000000");
    IcpCertificate.Info info = IcpCertificate.inspect(
        chain[1], new IcpCertificate.Options(List.of(), List.of(chain[0]), "2027-06-01", IcpCertificate.Purpose.SIGNING));
    assertEquals("eCPF", info.kind());
    assertEquals("12345678909", info.cpf());
    assertTrue(info.chainValid());
    assertEquals("chain_ok_revocation_unchecked", info.status());
    assertEquals("not_checked", info.revocation());
  }

  @ParameterizedTest
  @ValueSource(strings = {"hostile-chains.json", "hostile-chains-signed.json"})
  void hostileChainsEndFast(String file) throws Exception {
    Path path = Path.of("../../../spec/domains/icpCertificate", file);
    JsonObject doc = JsonParser.parseString(Files.readString(path)).getAsJsonObject();
    for (JsonElement el : doc.getAsJsonArray("sets")) {
      JsonObject set = el.getAsJsonObject();
      List<String> intermediates = new ArrayList<>();
      for (JsonElement pem : set.getAsJsonArray("intermediates")) intermediates.add(pem.getAsString());
      for (List<String> roots : List.of(List.<String>of(), List.of(doc.get("root").getAsString()))) {
        IcpCertificate.Options opts = new IcpCertificate.Options(
            intermediates, roots, doc.get("now").getAsString(), IcpCertificate.Purpose.ANY);
        IcpCertificate.Info info = assertTimeoutPreemptively(
            Duration.ofSeconds(2), () -> IcpCertificate.inspect(set.get("leaf").getAsString(), opts));
        assertFalse(info.chainValid());
        assertEquals("unknown_root", info.failureReason(), set.get("id").getAsString());
      }
    }
  }

  @Test
  void manyHostileCasEndFast() throws Exception {
    Path path = Path.of("../../../spec/domains/icpCertificate/hostile-chains-signed.json");
    JsonObject doc = JsonParser.parseString(Files.readString(path)).getAsJsonObject();
    JsonObject set = doc.getAsJsonArray("sets").get(0).getAsJsonObject();
    List<String> copies = new ArrayList<>();
    for (int i = 0; i < 128; i++) {
      String pem = set.getAsJsonArray("intermediates").get(i % 63).getAsString();
      byte[] der = Base64.getMimeDecoder().decode(pem.replaceAll("-----.*-----", ""));
      der[14] = (byte) (0x10 + i / 63); // the serial number
      copies.add("-----BEGIN CERTIFICATE-----\n" + Base64.getMimeEncoder().encodeToString(der)
          + "\n-----END CERTIFICATE-----\n");
    }
    IcpCertificate.Options opts = new IcpCertificate.Options(
        copies, List.of(), doc.get("now").getAsString(), IcpCertificate.Purpose.ANY);
    IcpCertificate.Info info = assertTimeoutPreemptively(
        Duration.ofSeconds(2), () -> IcpCertificate.inspect(set.get("leaf").getAsString(), opts));
    assertEquals("unknown_root", info.failureReason());
  }

  @Test
  void limitsTheSizeOfAllIntermediatesBeforeItReadsTheCertificate() {
    List<String> pems = new ArrayList<>(Collections.nCopies(8, "x".repeat(65_536)));
    IcpCertificate.Options atTheLimit = new IcpCertificate.Options(pems, null, null, null);
    BrasilInterfaceCryptoException ex = assertThrows(
        BrasilInterfaceCryptoException.class, () -> IcpCertificate.inspect("not-a-pem", atTheLimit));
    assertEquals(BrasilInterfaceCryptoException.ErrorKind.INVALID_INPUT, ex.getKind());
    pems.add("x");
    IcpCertificate.Options over = new IcpCertificate.Options(pems, null, null, null);
    ex = assertThrows(BrasilInterfaceCryptoException.class, () -> IcpCertificate.inspect("not-a-pem", over));
    assertEquals(BrasilInterfaceCryptoException.ErrorKind.INVALID_ARGUMENT, ex.getKind());
    assertEquals("icpCertificate.R1", ex.getRule());
    assertEquals("intermediatesPem", ex.getField());
  }

  @Test
  void refusesANullTextAndAnEmptyNow() {
    List<String> withNull = Collections.singletonList(null);
    BrasilInterfaceCryptoException ex = assertThrows(
        BrasilInterfaceCryptoException.class, () -> new IcpCertificate.Options(withNull, null, null, null));
    assertEquals("C-OPT-2", ex.getRule());
    assertEquals("intermediatesPem", ex.getField());
    ex = assertThrows(
        BrasilInterfaceCryptoException.class, () -> new IcpCertificate.Options(null, withNull, null, null));
    assertEquals("rootsPem", ex.getField());
    IcpCertificate.Options empty = new IcpCertificate.Options(null, null, "", null);
    ex = assertThrows(BrasilInterfaceCryptoException.class, () -> IcpCertificate.inspect("not-a-pem", empty));
    assertEquals("C-SIG-10", ex.getRule());
  }

  @Test
  void malformedCertificatesGiveInvalidInputOrAResult() throws Exception {
    Path path = Path.of("../../../spec/domains/icpCertificate/malformed.json");
    JsonObject doc = JsonParser.parseString(Files.readString(path)).getAsJsonObject();
    IcpCertificate.Options opts = new IcpCertificate.Options(
        List.of(doc.get("ca").getAsString()), List.of(doc.get("root").getAsString()), doc.get("now").getAsString(), null);
    for (String list : List.of("malformed", "refused", "noHolder")) {
      for (var entry : doc.getAsJsonObject(list).entrySet()) {
        try {
          IcpCertificate.Info info = IcpCertificate.inspect(entry.getValue().getAsString(), opts);
          assertFalse(list.equals("refused") && info.chainValid(), entry.getKey());
          assertFalse(list.equals("noHolder") && info.cpf() != null, entry.getKey());
        } catch (BrasilInterfaceCryptoException ex) {
          assertEquals(BrasilInterfaceCryptoException.ErrorKind.INVALID_INPUT, ex.getKind(), entry.getKey());
        }
      }
    }
  }

  @Test
  void deepNestingGivesInvalidInputOrAResultOnASmallStack() throws Exception {
    Path path = Path.of("../../../spec/domains/icpCertificate/nested.json");
    JsonObject doc = JsonParser.parseString(Files.readString(path)).getAsJsonObject();
    String ca = doc.get("ca").getAsString();
    List<String> failures = new ArrayList<>();
    Runnable run = () -> {
      for (var entry : doc.getAsJsonObject("certificates").entrySet()) {
        inspectNested(doc, entry.getValue().getAsString(), List.of(ca), entry.getKey(), failures);
      }
      for (var entry : doc.getAsJsonObject("intermediates").entrySet()) {
        List<String> cas = List.of(entry.getValue().getAsString(), ca);
        inspectNested(doc, doc.get("leaf").getAsString(), cas, "CA " + entry.getKey(), failures);
      }
    };
    Thread thread = new Thread(null, run, "small stack", 256 * 1024);
    thread.start();
    thread.join();
    assertEquals(List.of(), failures);
  }

  /** A new JVM, because an overflow while a class of a library loads would break it for the other tests. */
  @Test
  void aDeepCertificateOnASmallStackBreaksNothing() throws Exception {
    Process java = new ProcessBuilder(
        Path.of(System.getProperty("java.home"), "bin", "java").toString(), "-Xint",
        "-cp", System.getProperty("java.class.path"), SmallStack.class.getName())
        .redirectErrorStream(true).start();
    String out = new String(java.getInputStream().readAllBytes(), StandardCharsets.UTF_8);
    assertEquals("[] true", out.strip());
  }

  static final class SmallStack {
    public static void main(String[] args) throws Exception {
      Path path = Path.of("../../../spec/domains/icpCertificate/nested.json");
      JsonObject doc = JsonParser.parseString(Files.readString(path)).getAsJsonObject();
      List<String> ca = List.of(doc.get("ca").getAsString());
      Thread thread = new Thread(null, () -> {
        List<String> failures = new ArrayList<>();
        for (var entry : doc.getAsJsonObject("certificates").entrySet()) {
          inspectNested(doc, entry.getValue().getAsString(), ca, entry.getKey(), failures);
        }
        System.out.println(failures + " " + IcpCertificate.inspect(
            doc.get("leaf").getAsString(), new IcpCertificate.Options(
                ca, List.of(doc.get("root").getAsString()), doc.get("now").getAsString(), null)).chainValid());
      }, "small stack", 128 * 1024);
      thread.start();
      thread.join();
    }
  }

  private static void inspectNested(JsonObject doc, String leaf, List<String> cas, String id, List<String> failures) {
    try {
      IcpCertificate.inspect(leaf, new IcpCertificate.Options(
          cas, List.of(doc.get("root").getAsString()), doc.get("now").getAsString(), null));
    } catch (BrasilInterfaceCryptoException ex) {
      if (ex.getKind() != BrasilInterfaceCryptoException.ErrorKind.INVALID_INPUT) failures.add(id + ": " + ex);
    } catch (Throwable ex) {
      failures.add(id + ": " + ex);
    }
  }

  @Test
  void anExtensionThatCannotBeReadDoesNotPassSigning() throws Exception {
    Path path = Path.of("../../../spec/domains/icpCertificate/signing.json");
    JsonObject doc = JsonParser.parseString(Files.readString(path)).getAsJsonObject();
    IcpCertificate.Options opts = new IcpCertificate.Options(
        List.of(doc.get("ca").getAsString()), List.of(doc.get("root").getAsString()), doc.get("now").getAsString(),
        IcpCertificate.Purpose.SIGNING);
    for (var entry : doc.getAsJsonObject("refused").entrySet()) {
      try {
        assertFalse(IcpCertificate.inspect(entry.getValue().getAsString(), opts).chainValid(), entry.getKey());
      } catch (BrasilInterfaceCryptoException ex) {
        assertEquals(BrasilInterfaceCryptoException.ErrorKind.INVALID_INPUT, ex.getKind(), entry.getKey());
      }
    }
  }

  @Test
  void aChainWithLimitsIsRefusedAlsoWhenItObeysThem() throws Exception {
    Path path = Path.of("../../../spec/domains/icpCertificate/limited.json");
    JsonObject doc = JsonParser.parseString(Files.readString(path)).getAsJsonObject();
    for (var entry : doc.getAsJsonObject("chains").entrySet()) {
      JsonObject chain = entry.getValue().getAsJsonObject();
      IcpCertificate.Options opts = new IcpCertificate.Options(
          List.of(chain.get("ca").getAsString()), List.of(chain.get("root").getAsString()), doc.get("now").getAsString(),
          null);
      assertFalse(IcpCertificate.inspect(chain.get("leaf").getAsString(), opts).chainValid(), entry.getKey());
    }
  }

  @Test
  void theRootsOfThePackagePass() {
    for (String root : IcpRoots.DEFAULT_PEM) {
      assertTrue(IcpCertificate.inspect(root, new IcpCertificate.Options(null, null, "2026-06-01", null)).chainValid());
    }
  }

  @Test
  void rootOverThePemLimitIsHandledAsAMalformedOne() throws Exception {
    String[] chain = makeChain("20250101000000Z", "20280101000000Z", "digitalSignature", null, null, null);
    for (String root : List.of("not-a-pem", chain[0] + "x".repeat(65_537 - chain[0].length()))) {
      IcpCertificate.Info info = IcpCertificate.inspect(chain[1], new IcpCertificate.Options(
          List.of(), List.of(chain[0], root), "2027-06-01", IcpCertificate.Purpose.ANY));
      assertEquals("invalid_chain", info.failureReason());
    }
  }

  @Test
  void badCases() throws Exception {
    String[] chain = makeChain("20250101000000Z", "20260101000000Z", "digitalSignature", null,
        "2.16.76.1.3.3", "12345678000195");
    IcpCertificate.Info expired = IcpCertificate.inspect(
        chain[1], new IcpCertificate.Options(List.of(), List.of(chain[0]), "2026-06-01", IcpCertificate.Purpose.ANY));
    assertFalse(expired.chainValid());
    assertEquals("invalid", expired.status());
    assertEquals("expired", expired.failureReason());

    IcpCertificate.Info unknown = IcpCertificate.inspect(
        chain[1], new IcpCertificate.Options(List.of(), List.of(), "2025-06-01", IcpCertificate.Purpose.ANY));
    assertFalse(unknown.chainValid());
    assertEquals("unknown_root", unknown.failureReason());

    IcpCertificate.Info wrong = IcpCertificate.inspect(
        chain[1], new IcpCertificate.Options(List.of(), List.of(chain[0]), "2025-06-01", IcpCertificate.Purpose.CLIENT_AUTH));
    assertFalse(wrong.chainValid());
    assertEquals("wrong_purpose", wrong.failureReason());

    assertThrows(BrasilInterfaceCryptoException.class, () -> IcpCertificate.inspect("not-a-pem", null));
  }
}
