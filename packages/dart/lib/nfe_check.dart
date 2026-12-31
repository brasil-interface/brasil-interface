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

/// Input fields for [check] (`nfeCheck.R1`-`nfeCheck.R3`).
final class NfeCheckInput {
  /// Creates the input fields of one already-read NF-e.
  const new({
    required this.accessKey,
    required this.issuerCnpj,
    required this.recipientDocument,
    required this.productsTotalCents,
    required this.discountCents,
    required this.icmsDesonCents,
    required this.additionsCents,
    required this.invoiceTotalCents,
  });

  /// The 44-digit access key.
  final String accessKey;

  /// The issuer CNPJ.
  final String issuerCnpj;

  /// The recipient CPF or CNPJ, or empty when absent.
  final String recipientDocument;

  /// Total products amount in cents (`vProd`).
  final int productsTotalCents;

  /// Total discount amount in cents (`vDesc`).
  final int discountCents;

  /// Total ICMS desoneration amount in cents (`vICMSDeson`).
  final int icmsDesonCents;

  /// Sum of additions in cents (`vST + vFCPST + vFrete + vSeg + vOutro`
  /// `+ vII + vIPI + vIPIDevol + vServ`).
  final int additionsCents;

  /// Reported invoice total in cents (`vNF`).
  final int invoiceTotalCents;

  @override
  String toString() =>
      'NfeCheckInput(accessKey: $accessKey, issuerCnpj: $issuerCnpj, '
      'recipientDocument: $recipientDocument, '
      'productsTotalCents: $productsTotalCents, '
      'discountCents: $discountCents, icmsDesonCents: $icmsDesonCents, '
      'additionsCents: $additionsCents, '
      'invoiceTotalCents: $invoiceTotalCents)';
}

/// Input fields for [checkItem] (`nfeCheck.R4`).
final class NfeCheckItemInput {
  /// Creates the input fields of one NF-e item.
  const new({
    required this.ncmCode,
    required this.cfopCode,
    required this.taxSituation,
    required this.quantity,
    required this.unitPrice,
    required this.itemTotalCents,
  });

  /// The NCM code.
  final String ncmCode;

  /// The CFOP code.
  final String cfopCode;

  /// The CST or CSOSN code.
  final String taxSituation;

  /// Item quantity (`qCom`) as a non-negative decimal string (`11v0-4`).
  final String quantity;

  /// Item unit price (`vUnCom`) as a non-negative decimal string (`11v0-10`).
  final String unitPrice;

  /// Reported item total in cents (`vProd`).
  final int itemTotalCents;

  @override
  String toString() =>
      'NfeCheckItemInput(ncmCode: $ncmCode, cfopCode: $cfopCode, '
      'taxSituation: $taxSituation, quantity: $quantity, '
      'unitPrice: $unitPrice, itemTotalCents: $itemTotalCents)';
}

/// Computes the expected NF-e total (`vNF`, MOC 7.0 Anexo I W16-10) in cents
/// (`nfeCheck.R1`, `nfeCheck.R2`).
///
/// Does not apply the three official W16-10 exceptions (direct billing of new
/// vehicles, imports with CFOP 3xxx, NT 2013/005 for `vICMSDeson`) or
/// NT 2025.002's `W60` (`vNFTot` with IBS/CBS/IS).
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
///
/// Does not apply the three official W16-10 exceptions (direct billing of new
/// vehicles, imports with CFOP 3xxx, NT 2013/005 for `vICMSDeson`) or
/// NT 2025.002's `W60` (`vNFTot` with IBS/CBS/IS).
List<String> check(NfeCheckInput fields) {
  final issues = <String>[];
  final keyValid = nfe_key.isValid(fields.accessKey);
  if (!keyValid) {
    issues.add('invalid_access_key');
  }
  final issuerValid = cnpj.isValid(fields.issuerCnpj);
  if (!issuerValid) {
    issues.add('invalid_issuer_cnpj');
  }
  if (keyValid && issuerValid) {
    final keyIssuer = nfe_key.getInfo(fields.accessKey).issuer;
    final canonicalIssuer = cnpj.parse(fields.issuerCnpj);
    if (keyIssuer != canonicalIssuer) {
      issues.add('issuer_key_mismatch');
    }
  }
  if (fields.recipientDocument.trim().isNotEmpty &&
      !cpf.isValid(fields.recipientDocument) &&
      !cnpj.isValid(fields.recipientDocument)) {
    issues.add('invalid_recipient_document');
  }
  final amountsOk =
      fields.productsTotalCents >= 0 &&
      fields.discountCents >= 0 &&
      fields.icmsDesonCents >= 0 &&
      fields.additionsCents >= 0 &&
      fields.invoiceTotalCents >= 0;
  if (!amountsOk) {
    issues.add('negative_amount');
  } else {
    final expected =
        fields.productsTotalCents -
        fields.discountCents -
        fields.icmsDesonCents +
        fields.additionsCents;
    if (fields.invoiceTotalCents != expected) {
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
List<String> checkItem(NfeCheckItemInput fields) {
  final issues = <String>[];
  if (!ncm.isValid(fields.ncmCode)) {
    issues.add('invalid_ncm');
  }
  if (!cfop.isValid(fields.cfopCode)) {
    issues.add('invalid_cfop');
  }
  if (!cst.isValid(fields.taxSituation) &&
      !csosn.isValid(fields.taxSituation)) {
    issues.add('invalid_tax_situation');
  }
  final qScaled = _parseDecimalScaled(fields.quantity, 11, 4);
  final uScaled = _parseDecimalScaled(fields.unitPrice, 11, 10);
  if (qScaled == null || uScaled == null || fields.itemTotalCents < 0) {
    issues.add('invalid_amount');
  } else {
    final expectedCents = _roundHalfEvenDiv(qScaled * uScaled, _itemScale);
    final diff = expectedCents - BigInt.from(fields.itemTotalCents);
    if (diff > BigInt.one || diff < -BigInt.one) {
      issues.add('item_total_mismatch');
    }
  }
  return issues;
}
