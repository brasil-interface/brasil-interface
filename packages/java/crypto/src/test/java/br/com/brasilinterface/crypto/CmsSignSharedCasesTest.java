package br.com.brasilinterface.crypto;

import static org.junit.jupiter.api.Assertions.*;

import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Base64;
import org.junit.jupiter.api.Test;

final class CmsSignSharedCasesTest {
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
          password);
      JsonObject expect = tc.getAsJsonObject("expect");
      if (expect.has("error")) {
        JsonObject want = expect.getAsJsonObject("error");
        BrasilInterfaceCryptoException err =
            assertThrows(BrasilInterfaceCryptoException.class, () -> CmsSign.sign(input), id);
        assertEquals("invalid_input", want.get("kind").getAsString(), id);
        assertEquals(BrasilInterfaceCryptoException.ErrorKind.INVALID_INPUT, err.getKind(), id);
        assertEquals(want.get("rule").getAsString(), err.getRule(), id);
        assertEquals(want.get("field").getAsString(), err.getField(), id);
        assertFalse(err.getMessage().contains(password), id);
        continue;
      }
      JsonObject want = expect.getAsJsonObject("returns");
      CmsSign.Signature got = CmsSign.sign(input);
      assertEquals(want.get("format").getAsString(), got.format(), id);
      assertEquals(want.get("hashAlgorithm").getAsString(), got.hashAlgorithm(), id);
      assertEquals(want.get("signerSubject").getAsString(), got.signerSubject(), id);
      assertEquals(want.get("signerSerialNumber").getAsString(), got.signerSerialNumber(), id);
    }
  }
}
