/// Pre-send NF-e field checker over already-read fields (nfeCheck.R1 to R4).
///
/// Import with a prefix:
/// `import 'package:brasil_interface/nfe_check.dart' as nfe_check;`
library;

import 'package:brasil_interface/cfop.dart' as cfop;
import 'package:brasil_interface/cnpj.dart' as cnpj;
import 'package:brasil_interface/cpf.dart' as cpf;
import 'package:brasil_interface/csosn.dart' as csosn;
import 'package:brasil_interface/cst.dart' as cst;
import 'package:brasil_interface/ncm.dart' as ncm;
import 'package:brasil_interface/nfe_key.dart' as nfe_key;
import 'package:brasil_interface/src/errors.dart';
import 'package:brasil_interface/src/normalise.dart';

export 'package:brasil_interface/src/errors.dart'
    show BrasilInterfaceException, ErrorKind;

/// Computes the expected NF-e total (`vNF`, MOC 7.0 Anexo I W16-10) in cents
/// (`nfeCheck.R1`, `nfeCheck.R2`).
///
/// Throws `invalid_input` (`nfeCheck.R1`) if any amount is negative.
int expectedTotal(
  int productsTotalCents,
  int discountCents,
  int icmsDesonCents,
  int additionsCents,
) {
  if (productsTotalCents < 0 ||
      discountCents < 0 ||
      icmsDesonCents < 0 ||
      additionsCents < 0) {
    throw const BrasilInterfaceException(
      ErrorKind.invalidInput,
      'nfeCheck.expectedTotal',
      'nfeCheck.expectedTotal: all monetary amounts must be non-negative '
      'integers in cents',
      rule: 'nfeCheck.R1',
    );
  }
  return productsTotalCents - discountCents - icmsDesonCents + additionsCents;
}

/// Checks access key, issuer/recipient documents, and MOC 7.0 W16-10 total over
/// already-read NF-e fields (`nfeCheck.R3`).
List<String> check(
  String accessKey,
  String issuerCnpj,
  String recipientDocument,
  int productsTotalCents,
  int discountCents,
  int icmsDesonCents,
  int additionsCents,
  int invoiceTotalCents,
) {
  final issues = <String>[];
  final keyValid = nfe_key.isValid(accessKey);
  if (!keyValid) {
    issues.add('invalid_access_key');
  }
  final issuerValid = cnpj.isValid(issuerCnpj);
  if (!issuerValid) {
    issues.add('invalid_issuer_cnpj');
  }
  if (keyValid && issuerValid) {
    final keyIssuer = nfe_key.getInfo(accessKey).issuer;
    final canonicalIssuer = cnpj.parse(issuerCnpj);
    if (keyIssuer != canonicalIssuer) {
      issues.add('issuer_key_mismatch');
    }
  }
  if (recipientDocument.trim().isNotEmpty &&
      !cpf.isValid(recipientDocument) &&
      !cnpj.isValid(recipientDocument)) {
    issues.add('invalid_recipient_document');
  }
  final amountsOk =
      productsTotalCents >= 0 &&
      discountCents >= 0 &&
      icmsDesonCents >= 0 &&
      additionsCents >= 0 &&
      invoiceTotalCents >= 0;
  if (!amountsOk) {
    issues.add('negative_amount');
  } else {
    final expected =
        productsTotalCents - discountCents - icmsDesonCents + additionsCents;
    if (invoiceTotalCents != expected) {
      issues.add('total_mismatch');
    }
  }
  return issues;
}

final BigInt _itemScale = BigInt.parse('1000000000000'); // 10^12
final RegExp _decimalPattern = RegExp(r'^([0-9]+)(?:\.([0-9]+))?$');

BigInt? _parseDecimalScaled(String value, int maxInt, int maxFrac) {
  final s = trim(value);
  final match = _decimalPattern.firstMatch(s);
  if (match == null) return null;
  final intPart = match.group(1)!;
  final fracPart = match.group(2) ?? '';
  if (intPart.length > maxInt || fracPart.length > maxFrac) return null;
  return BigInt.parse(intPart + fracPart.padRight(maxFrac, '0'));
}

BigInt _roundHalfEvenDiv(BigInt numerator, BigInt denom) {
  var q = numerator ~/ denom;
  final r = numerator % denom;
  final twice = r * BigInt.two;
  if (twice > denom || (twice == denom && q.isOdd)) {
    q += BigInt.one;
  }
  return q;
}

/// Checks NCM, CFOP, CST/CSOSN, and item total (`qCom * vUnCom` vs `vProd` with
/// R$ 0.01 tolerance per MOC 7.0 I11-10) of one NF-e item (`nfeCheck.R4`).
List<String> checkItem(
  String ncmCode,
  String cfopCode,
  String taxSituation,
  String quantity,
  String unitPrice,
  int itemTotalCents,
) {
  final issues = <String>[];
  if (!ncm.isValid(ncmCode)) {
    issues.add('invalid_ncm');
  }
  if (!cfop.isValid(cfopCode)) {
    issues.add('invalid_cfop');
  }
  if (!cst.isValid(taxSituation) && !csosn.isValid(taxSituation)) {
    issues.add('invalid_tax_situation');
  }
  final qScaled = _parseDecimalScaled(quantity, 11, 4);
  final uScaled = _parseDecimalScaled(unitPrice, 11, 10);
  if (qScaled == null || uScaled == null || itemTotalCents < 0) {
    issues.add('negative_amount');
  } else {
    final expectedCents = _roundHalfEvenDiv(qScaled * uScaled, _itemScale);
    final diff = expectedCents - BigInt.from(itemTotalCents);
    if (diff > BigInt.one || diff < -BigInt.one) {
      issues.add('item_total_mismatch');
    }
  }
  return issues;
}
