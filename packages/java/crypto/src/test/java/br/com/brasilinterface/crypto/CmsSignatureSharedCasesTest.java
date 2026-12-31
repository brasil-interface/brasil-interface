package br.com.brasilinterface.crypto;

import static org.junit.jupiter.api.Assertions.*;

import com.google.gson.GsonBuilder;
import com.google.gson.JsonArray;
import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Base64;
import java.util.List;
import java.util.Locale;
import java.util.stream.Stream;
import org.junit.jupiter.api.DynamicTest;
import org.junit.jupiter.api.TestFactory;

final class CmsSignatureSharedCasesTest {
  /** The fields of a certificate that icpCertificate.json compares. */
  private static final List<String> CERTIFICATE_FIELDS =
      List.of("kind", "cpf", "cnpj", "chainValid", "revocation", "status", "failureReason");

  static JsonArray cases() throws Exception {
    return JsonParser.parseString(Files.readString(Path.of("../../../spec/cases/cmsSignature.json")))
        .getAsJsonObject().getAsJsonArray("cases");
  }

  static byte[] bytes(JsonObject tc, String field) {
    return Base64.getDecoder().decode(tc.getAsJsonArray("args").get(0).getAsJsonObject().get(field).getAsString());
  }

  static CmsSignature.Options options(JsonObject tc) {
    JsonObject options = tc.getAsJsonObject("options");
    return new CmsSignature.Options(
        list(options.getAsJsonArray("intermediatesPem")),
        list(options.getAsJsonArray("rootsPem")),
        options.get("now").getAsString());
  }

  @TestFactory
  Stream<DynamicTest> sharedCases() throws Exception {
    return cases().asList().stream().map(JsonElement::getAsJsonObject)
        .map(tc -> DynamicTest.dynamicTest(tc.get("id").getAsString(), () -> check(tc)));
  }

  private static void check(JsonObject tc) {
    byte[] content = bytes(tc, "contentBase64");
    byte[] signature = bytes(tc, "signatureBase64");
    CmsSignature.Options options = options(tc);
    JsonObject expect = tc.getAsJsonObject("expect");
    if (expect.has("error")) {
      JsonObject want = expect.getAsJsonObject("error");
      BrasilInterfaceCryptoException err = assertThrows(
          BrasilInterfaceCryptoException.class, () -> CmsSignature.inspect(content, signature, options));
      assertEquals(want.get("kind").getAsString(), err.getKind().name().toLowerCase(Locale.ROOT));
      assertEquals(want.get("rule").getAsString(), err.getRule());
      assertEquals(want.get("field").getAsString(), err.getField());
      assertEquals("cmsSignature.inspect", err.getFunction());
      return;
    }
    // The whole result, so that a name or a CPF that comes out of a signer that failed is seen.
    JsonObject got = new GsonBuilder().serializeNulls().create()
        .toJsonTree(CmsSignature.inspect(content, signature, options)).getAsJsonObject();
    for (JsonElement signer : got.getAsJsonArray("signers")) {
      if (signer.getAsJsonObject().get("certificate") instanceof JsonObject certificate) {
        certificate.keySet().retainAll(CERTIFICATE_FIELDS);
      }
    }
    assertEquals(expect.getAsJsonObject("returns"), got);
  }

  private static List<String> list(JsonArray array) {
    return array == null ? null : array.asList().stream().map(JsonElement::getAsString).toList();
  }
}
