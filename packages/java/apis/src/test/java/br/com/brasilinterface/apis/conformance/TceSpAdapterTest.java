package br.com.brasilinterface.apis.conformance;

import static org.junit.jupiter.api.Assertions.assertTrue;

import org.junit.jupiter.api.Test;

class TceSpAdapterTest {
  @Test
  void evalRejectsBadRecordShapes() {
    var nonObject = Eval.respond("{\"fn\":\"tceSp.listRevenues\",\"args\":[\"bad\"]}");
    assertTrue(nonObject.contains("\"field\":\"query\""), nonObject);
    var badYear =
        Eval.respond(
            "{\"fn\":\"tceSp.listRevenues\","
                + "\"args\":[{\"municipality\":\"alfa\",\"year\":2024.5,\"month\":1}]}");
    assertTrue(badYear.contains("\"year\""), badYear);
    var badMunicipality =
        Eval.respond(
            "{\"fn\":\"tceSp.listRevenues\","
                + "\"args\":[{\"municipality\":1,\"year\":2024,\"month\":1}]}");
    assertTrue(badMunicipality.contains("\"municipality\""), badMunicipality);
    var intFloat =
        Eval.respond(
            "{\"fn\":\"tceSp.listRevenues\","
                + "\"args\":[{\"municipality\":\"../x\",\"year\":2024.0,\"month\":1}]}");
    assertTrue(intFloat.contains("\"municipality\""), intFloat);
  }
}
