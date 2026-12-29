/// Pre-send NF-e field checker over already-read fields (nfeCheck.R1 to R3).
///
/// Import with a prefix:
/// `import 'package:brasil_interface/nfe_check.dart' as nfe_check;`
library;

import 'package:brasil_interface/cnpj.dart' as cnpj;
import 'package:brasil_interface/cpf.dart' as cpf;
import 'package:brasil_interface/nfe_key.dart' as nfe_key;
import 'package:brasil_interface/src/errors.dart';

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
      'nfeCheck.expectedTotal: all monetary amounts must be non-negative integers in cents',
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
