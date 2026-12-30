package br.com.brasilinterface;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.Optional;
import org.junit.jupiter.api.Test;

class NfeRejectionTest {
  @Test
  void acceptsThreeOrFourDigitsWithSpacesAtAnyPlaceAndAtTheEnds() {
    assertTrue(NfeRejection.isValid("100"));
    assertTrue(NfeRejection.isValid("204"));
    assertTrue(NfeRejection.isValid("301"));
    assertTrue(NfeRejection.isValid("1000"));
    assertTrue(NfeRejection.isValid("1368"));
    assertTrue(NfeRejection.isValid(" 204 "));
    assertTrue(NfeRejection.isValid("2 04"));
    assertTrue(NfeRejection.isValid("1 000"));
  }

  @Test
  void rejectsUnknownCodesWrongLengthsLettersAndFullwidthDigits() {
    assertFalse(NfeRejection.isValid("000"));
    assertFalse(NfeRejection.isValid("20"));
    assertFalse(NfeRejection.isValid("2040"));
    assertFalse(NfeRejection.isValid("20400"));
    assertFalse(NfeRejection.isValid("20A"));
    assertFalse(NfeRejection.isValid(""));
    assertFalse(NfeRejection.isValid("２０４"));
    assertFalse(NfeRejection.isValid(null));
  }

  @Test
  void returnsRecordOfCodeAndNoneForUnknownOne() {
    assertEquals(
        Optional.of(
            new NfeRejection.NfeRejectionInfo(
                "100", "processing", "Autorizado o uso da NF-e", Optional.empty())),
        NfeRejection.get("100"));
    assertEquals(
        Optional.of(
            new NfeRejection.NfeRejectionInfo(
                "204",
                "rejected",
                "Rejeição: Duplicidade de NF-e [nRec:999999999999999]",
                Optional.of(
                    "Consulte a chave de acesso na SEFAZ; esta numeração e série já foi autorizada"
                        + " anteriormente."))),
        NfeRejection.get(" 204 "));
    assertEquals(
        Optional.of(
            new NfeRejection.NfeRejectionInfo(
                "301",
                "denied",
                "Uso Denegado: Irregularidade fiscal do emitente",
                Optional.of(
                    "Regularize a situação cadastral do emitente junto à SEFAZ da UF antes de"
                        + " emitir novas notas."))),
        NfeRejection.get("301"));
    assertEquals(
        Optional.of(
            new NfeRejection.NfeRejectionInfo(
                "1000",
                "rejected",
                "Município do fato gerador do IBS informado indevidamente",
                Optional.empty())),
        NfeRejection.get("1000"));
    assertEquals(
        Optional.of(
            new NfeRejection.NfeRejectionInfo(
                "1368",
                "rejected",
                "Código de Crédito Presumido (cCredPres) da Operação não permitido [nItem: 999]",
                Optional.empty())),
        NfeRejection.get("1368"));
    assertEquals(Optional.empty(), NfeRejection.get("000"));
    assertEquals(Optional.empty(), NfeRejection.get(""));
    assertEquals(Optional.empty(), NfeRejection.get(null));
  }
}
