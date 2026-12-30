package br.com.brasilinterface.crypto;

import static org.junit.jupiter.api.Assertions.*;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import org.junit.jupiter.api.Test;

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
        chain[1], new IcpCertificate.Options(List.of(), List.of(chain[0]), "2026-06-01", IcpCertificate.Purpose.SIGNING));
    assertEquals("eCPF", info.kind());
    assertEquals("12345678909", info.cpf());
    assertTrue(info.chainValid());
    assertEquals("chain_ok_revocation_unchecked", info.status());
    assertEquals("not_checked", info.revocation());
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
