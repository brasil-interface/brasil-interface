package br.com.brasilinterface.crypto;

import static org.junit.jupiter.api.Assertions.*;

import com.google.gson.JsonArray;
import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import org.junit.jupiter.api.DynamicTest;
import org.junit.jupiter.api.TestFactory;

final class SharedCasesTest {
  @TestFactory
  List<DynamicTest> sharedCases() throws Exception {
    Path path = Path.of("../../../spec/cases/icpCertificate.json");
    JsonObject doc = JsonParser.parseString(Files.readString(path)).getAsJsonObject();
    List<DynamicTest> tests = new ArrayList<>();
    for (JsonElement el : doc.getAsJsonArray("cases")) {
      JsonObject tc = el.getAsJsonObject();
      tests.add(DynamicTest.dynamicTest(tc.get("id").getAsString(), () -> check(tc)));
    }
    return tests;
  }

  private static void check(JsonObject tc) {
    String id = tc.get("id").getAsString();
    String pem = tc.getAsJsonArray("args").get(0).getAsString();
    JsonObject optsObj = tc.has("options") ? tc.getAsJsonObject("options") : new JsonObject();
    List<String> intermediates = toList(optsObj.getAsJsonArray("intermediatesPem"));
    List<String> roots = toList(optsObj.getAsJsonArray("rootsPem"));
    String now = optsObj.has("now") && !optsObj.get("now").isJsonNull() ? optsObj.get("now").getAsString() : null;
    String pStr = optsObj.has("purpose") && !optsObj.get("purpose").isJsonNull() ? optsObj.get("purpose").getAsString() : "any";
    IcpCertificate.Purpose purpose = switch (pStr) {
      case "signing" -> IcpCertificate.Purpose.SIGNING;
      case "clientAuth" -> IcpCertificate.Purpose.CLIENT_AUTH;
      default -> IcpCertificate.Purpose.ANY;
    };
    IcpCertificate.Options opts = new IcpCertificate.Options(intermediates, roots, now, purpose);
    JsonObject exp = tc.getAsJsonObject("expect");
    if (exp.has("error")) {
      JsonObject errObj = exp.getAsJsonObject("error");
      BrasilInterfaceCryptoException ex =
          assertThrows(BrasilInterfaceCryptoException.class, () -> IcpCertificate.inspect(pem, opts), id);
      BrasilInterfaceCryptoException.ErrorKind wantKind =
          "invalid_argument".equals(errObj.get("kind").getAsString())
              ? BrasilInterfaceCryptoException.ErrorKind.INVALID_ARGUMENT
              : BrasilInterfaceCryptoException.ErrorKind.INVALID_INPUT;
      assertEquals(wantKind, ex.getKind(), id);
      assertEquals(errObj.get("rule").getAsString(), ex.getRule(), id);
      if (errObj.has("field")) {
        assertEquals(errObj.get("field").getAsString(), ex.getField(), id);
      }
      return;
    }
    IcpCertificate.Info info = IcpCertificate.inspect(pem, opts);
    JsonObject want = exp.getAsJsonObject("returns");
    assertEquals(want.get("kind").getAsString(), info.kind(), id);
    assertEquals(asNullableString(want.get("cpf")), info.cpf(), id);
    assertEquals(asNullableString(want.get("cnpj")), info.cnpj(), id);
    assertEquals(want.get("chainValid").getAsBoolean(), info.chainValid(), id);
    assertEquals(want.get("revocation").getAsString(), info.revocation(), id);
    assertEquals(want.get("status").getAsString(), info.status(), id);
    if (want.has("purposes")) assertEquals(toList(want.getAsJsonArray("purposes")), info.purposes(), id);
    JsonElement reason = want.get("failureReason");
    if (reason.isJsonArray()) { // the reasons the rule allows (icpCertificate.R3)
      assertTrue(toList(reason.getAsJsonArray()).contains(info.failureReason()), id + ": " + info.failureReason());
    } else {
      assertEquals(asNullableString(reason), info.failureReason(), id);
    }
  }

  private static List<String> toList(JsonArray arr) {
    List<String> out = new ArrayList<>();
    if (arr != null) {
      for (JsonElement e : arr) out.add(e.getAsString());
    }
    return out;
  }

  private static String asNullableString(JsonElement el) {
    return el == null || el.isJsonNull() ? null : el.getAsString();
  }
}
