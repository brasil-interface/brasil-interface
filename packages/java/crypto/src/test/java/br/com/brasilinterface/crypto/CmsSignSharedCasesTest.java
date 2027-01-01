package br.com.brasilinterface.crypto;

import static org.junit.jupiter.api.Assertions.*;

import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Base64;
import org.bouncycastle.asn1.cms.CMSAttributes;
import org.bouncycastle.cert.X509CertificateHolder;
import org.bouncycastle.cert.jcajce.JcaX509CertificateConverter;
import org.bouncycastle.cms.CMSProcessableByteArray;
import org.bouncycastle.cms.CMSSignedData;
import org.bouncycastle.cms.SignerInformation;
import org.bouncycastle.cms.jcajce.JcaSimpleSignerInfoVerifierBuilder;
import org.junit.jupiter.api.Test;

final class CmsSignSharedCasesTest {
  /** The signature covers signed attributes, and those cover the content. */
  private static void assertSigns(byte[] der, byte[] content, String id) throws Exception {
    CMSSignedData signed = new CMSSignedData(new CMSProcessableByteArray(content), der);
    SignerInformation signer = signed.getSignerInfos().iterator().next();
    X509CertificateHolder cert = (X509CertificateHolder) signed.getCertificates().getMatches(signer.getSID()).iterator().next();
    // By key: a verifier made from the certificate refuses an expired one (cmsSign.R6).
    var key = new JcaX509CertificateConverter().getCertificate(cert).getPublicKey();
    assertTrue(signer.verify(new JcaSimpleSignerInfoVerifierBuilder().build(key)), id);
    assertNotNull(signer.getSignedAttributes().get(CMSAttributes.messageDigest), id);
  }

  @Test
  void allSharedCasesPass() throws Exception {
    JsonObject doc = JsonParser.parseString(Files.readString(Path.of("../../../spec/cases/cmsSign.json"))).getAsJsonObject();
    for (JsonElement el : doc.getAsJsonArray("cases")) {
      JsonObject tc = el.getAsJsonObject();
      String id = tc.get("id").getAsString();
      JsonObject arg = tc.getAsJsonArray("args").get(0).getAsJsonObject();
      String password = arg.get("password").getAsString();
      CmsSign.Input input = new CmsSign.Input(
          arg.get("contentUtf8").getAsString().getBytes(StandardCharsets.UTF_8),
          Base64.getDecoder().decode(arg.get("pfxBase64").getAsString()),
          password,
          arg.has("hashAlgorithm") ? arg.get("hashAlgorithm").getAsString() : null);
      JsonObject expect = tc.getAsJsonObject("expect");
      if (expect.has("error")) {
        JsonObject want = expect.getAsJsonObject("error");
        BrasilInterfaceCryptoException err =
            assertThrows(BrasilInterfaceCryptoException.class, () -> CmsSign.sign(input), id);
        assertEquals(want.get("kind").getAsString(), err.getKind().name().toLowerCase(java.util.Locale.ROOT), id);
        assertEquals(want.get("rule").getAsString(), err.getRule(), id);
        assertEquals(want.get("field").getAsString(), err.getField(), id);
        assertFalse(!password.isEmpty() && err.getMessage().contains(password), id);
        continue;
      }
      JsonObject want = expect.getAsJsonObject("returns");
      CmsSign.Signature got = CmsSign.sign(input);
      assertSigns(got.signature(), input.content(), id);
      assertEquals(want.get("format").getAsString(), got.format(), id);
      assertEquals(want.get("hashAlgorithm").getAsString(), got.hashAlgorithm(), id);
      assertEquals(want.get("signerSubject").getAsString(), got.signerSubject(), id);
      assertEquals(want.get("signerSerialNumber").getAsString(), got.signerSerialNumber(), id);
    }
  }
}
