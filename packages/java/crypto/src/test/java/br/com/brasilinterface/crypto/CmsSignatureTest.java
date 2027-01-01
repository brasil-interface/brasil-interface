package br.com.brasilinterface.crypto;

import static org.junit.jupiter.api.Assertions.*;

import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Path;
import java.security.GeneralSecurityException;
import java.security.MessageDigest;
import java.security.Provider;
import java.security.Security;
import java.time.Duration;
import java.time.Instant;
import java.util.Arrays;
import java.util.HexFormat;
import java.util.List;
import org.bouncycastle.asn1.ASN1Encodable;
import org.bouncycastle.asn1.DEROctetString;
import org.bouncycastle.asn1.DERSequence;
import org.bouncycastle.asn1.DERSet;
import org.bouncycastle.asn1.cms.Attribute;
import org.bouncycastle.asn1.cms.AttributeTable;
import org.bouncycastle.asn1.cms.ContentInfo;
import org.bouncycastle.asn1.cms.SignedData;
import org.bouncycastle.asn1.pkcs.PKCSObjectIdentifiers;
import org.bouncycastle.cms.CMSSignedData;
import org.bouncycastle.cms.SignerInformation;
import org.bouncycastle.cms.SignerInformationStore;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.function.Executable;

final class CmsSignatureTest {
  private static final String PASSED = "signatures_ok_revocation_unchecked";

  private static JsonObject sharedCase(String name) throws Exception {
    for (JsonElement el : CmsSignatureSharedCasesTest.cases()) {
      if (el.getAsJsonObject().get("id").getAsString().equals("cmsSignature.inspect." + name)) return el.getAsJsonObject();
    }
    throw new IllegalArgumentException(name);
  }

  private static CmsSignature.Info inspect(JsonObject tc, byte[] signature) {
    return CmsSignature.inspect(
        CmsSignatureSharedCasesTest.bytes(tc, "contentBase64"), signature, CmsSignatureSharedCasesTest.options(tc));
  }

  private static void assertRefuses(
      BrasilInterfaceCryptoException.ErrorKind kind, String rule, String field, Executable call) {
    BrasilInterfaceCryptoException err = assertThrows(BrasilInterfaceCryptoException.class, call);
    assertEquals(kind, err.getKind());
    assertEquals(rule, err.getRule());
    assertEquals(field, err.getField());
    assertEquals("cmsSignature.inspect", err.getFunction());
  }

  private static void assertInvalidInput(String rule, String field, Executable call) {
    assertRefuses(BrasilInterfaceCryptoException.ErrorKind.INVALID_INPUT, rule, field, call);
  }

  @Test
  void anOutputOfCmsSignPasses() throws Exception {
    byte[][] pair = CmsSignTest.makeTestPfx(2048, "test-only-pass");
    byte[] content = "TEST-ONLY document".getBytes(StandardCharsets.UTF_8);
    for (String hash : List.of("SHA-256", "SHA-384", "SHA-512")) {
      byte[] signature = CmsSign.sign(new CmsSign.Input(content, pair[0], "test-only-pass", hash)).signature();
      String root = new String(pair[1], StandardCharsets.US_ASCII);
      CmsSignature.Info info =
          CmsSignature.inspect(content, signature, new CmsSignature.Options(null, List.of(root), null));
      assertEquals(PASSED, info.status());
      assertEquals(hash, info.signers().get(0).hashAlgorithm());
      assertEquals("CN=TEST-ONLY A1 Signer", info.signers().get(0).certificate().subject());
      // Without a now, the present time is the one that was used.
      Duration age = Duration.between(Instant.parse(info.checkedAt()), Instant.now());
      assertTrue(!age.isNegative() && age.toMinutes() < 5, info.checkedAt());
      assertEquals(20, info.checkedAt().length());

      // Without options the roots are those of ICP-Brasil.
      CmsSignature.Signer other = CmsSignature.inspect(content, signature, null).signers().get(0);
      assertEquals("unknown_root", other.certificateFailure());
      assertNull(other.certificate());
    }
  }

  @Test
  void takesOneMebibyteAndNoMore() throws Exception {
    JsonObject tc = sharedCase("sha256_bound");
    byte[] file = CmsSignatureSharedCasesTest.bytes(tc, "signatureBase64");
    int padding = 1_000_000;
    padding += CmsSignature.MAX_SIGNATURE_BYTES - withUnsignedBytes(file, padding).length;
    byte[] largest = withUnsignedBytes(file, padding);
    assertEquals(1_048_576, largest.length);
    assertEquals(PASSED, inspect(tc, largest).status());
    byte[] tooLarge = withUnsignedBytes(file, padding + 1);
    assertInvalidInput("cmsSignature.R1", "signature", () -> inspect(tc, tooLarge));
  }

  private static byte[] withUnsignedBytes(byte[] file, int size) throws Exception {
    CMSSignedData signed = new CMSSignedData(file);
    AttributeTable unsigned = new AttributeTable(new Attribute(
        PKCSObjectIdentifiers.id_aa_signatureTimeStampToken, new DERSet(new DEROctetString(new byte[size]))));
    SignerInformation signer = signed.getSignerInfos().iterator().next();
    return CMSSignedData.replaceSigners(
        signed, new SignerInformationStore(SignerInformation.replaceUnsignedAttributes(signer, unsigned))).getEncoded("DER");
  }

  @Test
  void takesSixtyFourCertificatesAndNoMore() throws Exception {
    JsonObject tc = sharedCase("sha256_bound");
    byte[] file = CmsSignatureSharedCasesTest.bytes(tc, "signatureBase64");
    assertEquals(PASSED, inspect(tc, withCertificates(file, 64)).status());
    byte[] tooMany = withCertificates(file, 65);
    assertInvalidInput("cmsSignature.R2", "signature", () -> inspect(tc, tooMany));
  }

  /** The limit is on the options, and a file that goes over it never raises it (cmsSignature.R7). */
  @Test
  void takesAsManyIntermediateCharactersAsAllowed() throws Exception {
    JsonObject tc = sharedCase("as_many_intermediates_as_allowed");
    byte[] content = CmsSignatureSharedCasesTest.bytes(tc, "contentBase64");
    byte[] file = CmsSignatureSharedCasesTest.bytes(tc, "signatureBase64");
    List<String> roots = CmsSignatureSharedCasesTest.options(tc).rootsPem();
    CmsSignature.Options most = new CmsSignature.Options(List.of("x".repeat(524_288)), roots, "2026-06-01");
    CmsSignature.Options over = new CmsSignature.Options(List.of("x".repeat(524_289)), roots, "2026-06-01");
    assertRefuses(BrasilInterfaceCryptoException.ErrorKind.INVALID_ARGUMENT, "cmsSignature.R7", "intermediatesPem",
        () -> CmsSignature.inspect(null, null, over));

    CmsSignature.Signer signer = CmsSignature.inspect(content, file, most).signers().get(0);
    assertEquals("certificate_not_accepted", signer.failureReason());
    assertEquals("unknown_root", signer.certificateFailure());
    assertNull(signer.certificate());

    // The certificate of the signer is not an intermediate, so a file with no other one adds nothing.
    JsonObject alone = sharedCase("rsa_8192");
    byte[] one = CmsSignatureSharedCasesTest.bytes(alone, "signatureBase64");
    assertEquals(PASSED, CmsSignature.inspect(content, one, most).status());
  }

  private static byte[] withCertificates(byte[] file, int count) throws Exception {
    ContentInfo info = ContentInfo.getInstance(file);
    SignedData data = SignedData.getInstance(info.getContent());
    ASN1Encodable[] certificates = new ASN1Encodable[count];
    Arrays.fill(certificates, data.getCertificates().getObjectAt(0));
    certificates[count - 1] = data.getCertificates().getObjectAt(1);
    return new ContentInfo(info.getContentType(), new SignedData(
        data.getDigestAlgorithms(), data.getEncapContentInfo(), new DERSet(certificates), null, data.getSignerInfos()))
        .getEncoded("DER");
  }

  @Test
  void refusesNullArguments() throws Exception {
    JsonObject tc = sharedCase("sha256_bound");
    byte[] file = CmsSignatureSharedCasesTest.bytes(tc, "signatureBase64");
    assertInvalidInput("cmsSignature.R1", "content", () -> CmsSignature.inspect(null, file, null));
    assertInvalidInput("cmsSignature.R1", "signature", () -> CmsSignature.inspect(new byte[] {1}, null, null));
  }

  @Test
  void refusesBadOptionsBeforeTheRequest() {
    var argument = BrasilInterfaceCryptoException.ErrorKind.INVALID_ARGUMENT;
    List<String> withNull = Arrays.asList("x", null);
    assertRefuses(argument, "C-OPT-2", "rootsPem", () -> new CmsSignature.Options(null, withNull, null));
    assertRefuses(argument, "C-OPT-2", "intermediatesPem", () -> new CmsSignature.Options(withNull, null, null));
    assertRefuses(argument, "C-OPT-2", "rootsPem",
        () -> CmsSignature.inspect(null, null, new CmsSignature.Options(null, List.of("not-a-pem"), null)));
    assertRefuses(argument, "C-SIG-10", "now",
        () -> CmsSignature.inspect(null, null, new CmsSignature.Options(null, null, "2026-2-3")));
  }

  @Test
  void refusesASigningTimeThatIsNotOne() throws Exception {
    JsonObject tc = sharedCase("generalized_time");
    String file = new String(CmsSignatureSharedCasesTest.bytes(tc, "signatureBase64"), StandardCharsets.ISO_8859_1);
    assertTrue(file.contains("20240510120000Z"));
    // A fraction of a second, or an offset: RFC 5652 11.3 allows neither.
    for (String time : List.of("202405101200.5Z", "2024051012+0000", "2024051012-0300")) {
      byte[] changed = file.replace("20240510120000Z", time).getBytes(StandardCharsets.ISO_8859_1);
      CmsSignature.Signer signer = inspect(tc, changed).signers().get(0);
      assertEquals("malformed_signed_attributes", signer.failureReason(), time);
      assertNull(signer.claimedSigningTime(), time);
    }
    // The library does not read these at all.
    for (String time : List.of("202405101200000", "20241310120000Z", "20240230120000Z")) {
      byte[] changed = file.replace("20240510120000Z", time).getBytes(StandardCharsets.ISO_8859_1);
      assertInvalidInput("cmsSignature.R1", "signature", () -> inspect(tc, changed));
    }
  }

  /** Without signingCertificateV2 the bytes of the certificate can change and the signature still passes. */
  @Test
  void namesTheCheckThatCannotReadTheCertificate() throws Exception {
    JsonObject tc = sharedCase("no_binding");
    // The modulus is no longer an INTEGER.
    CmsSignature.Signer key = inspect(tc, replace(tc, "3082010a02820101", "3082010a43820101")).signers().get(0);
    assertEquals("unsupported_algorithm", key.failureReason());
    // The value of basicConstraints is an OCTET STRING: BouncyCastle reads such a certificate, the JDK does not.
    CmsSignature.Signer chain =
        inspect(tc, replace(tc, "0603551d130101ff04023000", "0603551d130101ff04020400")).signers().get(0);
    assertEquals("certificate_not_accepted", chain.failureReason());
    assertEquals("invalid_chain", chain.certificateFailure());
    assertNull(chain.certificate());
  }

  @Test
  void anExtendedKeyUsageThatCannotBeReadFails() throws Exception {
    byte[][] pair = CmsSignTest.makeTestPfx(
        List.of("-addext", "extendedKeyUsage=DER:02:01:01"), 2048, "test-only-pass");
    byte[] content = {1};
    byte[] signature = CmsSign.sign(new CmsSign.Input(content, pair[0], "test-only-pass")).signature();
    String root = new String(pair[1], StandardCharsets.US_ASCII);
    CmsSignature.Signer signer =
        CmsSignature.inspect(content, signature, new CmsSignature.Options(null, List.of(root), null)).signers().get(0);
    assertEquals("wrong_purpose", signer.certificateFailure());
    assertNull(signer.certificate());
  }

  @Test
  void aKeyIdentifierThatCannotBeReadNamesNoCertificate() throws Exception {
    // The identifier is a UTF8String in place of an OCTET STRING.
    JsonObject tc = sharedCase("subject_key_id");
    List<CmsSignature.Signer> signers =
        inspect(tc, replace(tc, "0603551d0e04160414", "0603551d0e04160c14")).signers();
    assertEquals("signer_certificate_missing", signers.get(0).failureReason());
    assertNull(signers.get(0).certificate());
  }

  /** The library refuses the whole file for it, although no unsigned attribute is read (cmsSignature.R5). */
  @Test
  void refusesAFileWithAnImpossibleDateInAnUnsignedAttribute() throws Exception {
    JsonObject tc = sharedCase("unsigned_signing_time");
    String month13 = HexFormat.of().formatHex("241310120000Z".getBytes(StandardCharsets.US_ASCII));
    byte[] changed = replace(tc, "3234303531303132303030305a", month13);
    assertInvalidInput("cmsSignature.R1", "signature", () -> inspect(tc, changed));
  }

  private static byte[] replace(JsonObject tc, String from, String to) {
    String file = HexFormat.of().formatHex(CmsSignatureSharedCasesTest.bytes(tc, "signatureBase64"));
    assertTrue(file.contains(from));
    return HexFormat.of().parseHex(file.replace(from, to));
  }

  @Test
  void refusesAVeryDeepFile() {
    byte[] deep = new byte[CmsSignature.MAX_SIGNATURE_BYTES];
    for (int i = 0; i < deep.length; i += 2) {
      deep[i] = 0x30;
      deep[i + 1] = (byte) 0x80;
    }
    assertInvalidInput("cmsSignature.R1", "signature", () -> CmsSignature.inspect(new byte[] {1}, deep, null));
  }

  /** The library may refuse the depth, or not: both are right (cmsSignature.R1). */
  @Test
  void aDeepUnsignedAttributeGivesInvalidInputOrPasses() throws Exception {
    JsonObject tc = sharedCase("sha256_bound");
    byte[] file = withDeepUnsignedAttribute(CmsSignatureSharedCasesTest.bytes(tc, "signatureBase64"), 100);
    try {
      assertEquals(PASSED, inspect(tc, file).status());
    } catch (BrasilInterfaceCryptoException ex) {
      assertEquals(BrasilInterfaceCryptoException.ErrorKind.INVALID_INPUT, ex.getKind());
      assertEquals("cmsSignature.R1", ex.getRule());
    }
  }

  /** In a new Java, because the classes that this one has loaded need less stack. */
  @Test
  void aDeepFileOnASmallStackGivesInvalidInputAndBreaksNothing() throws Exception {
    Process java = new ProcessBuilder(
        Path.of(System.getProperty("java.home"), "bin", "java").toString(), "-Xint",
        "-cp", System.getProperty("java.class.path"), SmallStack.class.getName())
        .redirectErrorStream(true).start();
    String out = new String(java.getInputStream().readAllBytes(), StandardCharsets.UTF_8);
    assertEquals("INVALID_INPUT ".repeat(12) + PASSED, out.strip());
  }

  static final class SmallStack {
    public static void main(String[] args) throws Exception {
      JsonObject tc = sharedCase("sha256_bound");
      byte[] good = CmsSignatureSharedCasesTest.bytes(tc, "signatureBase64");
      Thread thread = new Thread(null, () -> {
        for (int depth = 5; depth <= 60; depth += 5) {
          // Each SEQUENCE has only the next one.
          byte[] deep = new byte[2 * depth];
          for (int i = 0; i < depth; i++) {
            deep[2 * i] = 0x30;
            deep[2 * i + 1] = (byte) (2 * (depth - 1 - i));
          }
          try {
            System.out.print(inspect(tc, deep).status() + " ");
          } catch (BrasilInterfaceCryptoException ex) {
            System.out.print(ex.getKind() + " ");
          } catch (Throwable ex) {
            System.out.print(ex + " ");
          }
        }
        System.out.println(inspect(tc, good).status());
      }, "small stack", 128 * 1024);
      thread.start();
      thread.join();
    }
  }

  private static DERSequence nested(int depth) {
    DERSequence value = new DERSequence();
    for (int i = 1; i < depth; i++) value = new DERSequence(value);
    return value;
  }

  private static byte[] withDeepUnsignedAttribute(byte[] file, int depth) throws Exception {
    CMSSignedData signed = new CMSSignedData(file);
    AttributeTable unsigned = new AttributeTable(
        new Attribute(PKCSObjectIdentifiers.id_aa_signatureTimeStampToken, new DERSet(nested(depth))));
    SignerInformation signer = signed.getSignerInfos().iterator().next();
    return CMSSignedData.replaceSigners(
        signed, new SignerInformationStore(SignerInformation.replaceUnsignedAttributes(signer, unsigned))).getEncoded("DER");
  }

  @Test
  void hashesTheContentOnceForAllSigners() throws Exception {
    JsonObject tc = sharedCase("sixteen_signers");
    CountingSha256.counted = CmsSignatureSharedCasesTest.bytes(tc, "contentBase64");
    CountingSha256.count = 0;
    Provider counting = new Provider("counting", "1", "") {};
    counting.put("MessageDigest.SHA-256", CountingSha256.class.getName());
    Security.insertProviderAt(counting, 1);
    try {
      assertEquals(PASSED, inspect(tc, CmsSignatureSharedCasesTest.bytes(tc, "signatureBase64")).status());
    } finally {
      Security.removeProvider("counting");
    }
    assertEquals(1, CountingSha256.count);
  }

  /** Counts how many times one message is hashed. */
  public static final class CountingSha256 extends MessageDigest {
    private static byte[] counted;
    private static int count;
    private final ByteArrayOutputStream bytes = new ByteArrayOutputStream();

    public CountingSha256() {
      super("SHA-256");
    }

    @Override
    protected void engineUpdate(byte input) {
      bytes.write(input);
    }

    @Override
    protected void engineUpdate(byte[] input, int offset, int length) {
      bytes.write(input, offset, length);
    }

    @Override
    protected byte[] engineDigest() {
      byte[] message = bytes.toByteArray();
      bytes.reset();
      if (Arrays.equals(message, counted)) count++;
      try {
        return MessageDigest.getInstance("SHA-256", "SUN").digest(message);
      } catch (GeneralSecurityException ex) {
        throw new IllegalStateException(ex);
      }
    }

    @Override
    protected void engineReset() {
      bytes.reset();
    }
  }

  /** Whatever byte is changed, only a documented error comes out, and never a pass with another person. */
  @Test
  void aChangedByteNeverEscapesAsAnotherException() throws Exception {
    JsonObject tc = sharedCase("sha256_bound");
    byte[] file = CmsSignatureSharedCasesTest.bytes(tc, "signatureBase64");
    for (int i = 0; i < file.length; i++) {
      byte[] changed = file.clone();
      changed[i] ^= 0x41;
      try {
        CmsSignature.Info info = inspect(tc, changed);
        for (CmsSignature.Signer signer : info.signers()) {
          if (signer.certificate() != null) assertEquals("12345678909", signer.certificate().cpf(), "byte " + i);
          assertEquals(signer.failureReason() == null, signer.certificate() != null, "byte " + i);
        }
      } catch (BrasilInterfaceCryptoException ex) {
        assertEquals(BrasilInterfaceCryptoException.ErrorKind.INVALID_INPUT, ex.getKind(), "byte " + i);
      }
    }
  }

  @Test
  void noPartOfTheContentComesOut() throws Exception {
    for (JsonElement el : CmsSignatureSharedCasesTest.cases()) {
      JsonObject tc = el.getAsJsonObject();
      String out;
      try {
        out = inspect(tc, CmsSignatureSharedCasesTest.bytes(tc, "signatureBase64")).toString();
      } catch (BrasilInterfaceCryptoException ex) {
        assertNull(ex.getCause());
        out = ex.toString();
      }
      assertFalse(out.contains("contract") || out.contains("another document"), tc.get("id").getAsString());
    }
  }
}
