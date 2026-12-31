import 'dart:convert';
import 'dart:io';

import 'package:brasil_interface_apis/src/errors.dart';

const String _rule = 'receivedInvoice.R2';
final RegExp _beginLine = RegExp(r'(?:^|\n)-----BEGIN ');

/// Throws `invalid_argument` unless [pem] is certificates that can be read
/// (receivedInvoice.R1, R2).
void requireCertificates(String fn, String field, String rule, String pem) {
  // Not useCertificateChainBytes: it also refuses a good certificate whose key
  // the TLS does not take, which is an error of its own, after the others.
  if (!_hasWholeBlocks(pem) ||
      !_loads((tls) => tls.setTrustedCertificatesBytes(utf8.encode(pem)))) {
    throw badArgument(fn, field, rule, '$field must be certificates in PEM');
  }
}

/// Throws `invalid_argument` unless [pem] has a key that is not encrypted
/// (receivedInvoice.R2).
void requireKey(String fn, String pem) {
  if (!_hasWholeBlocks(pem) ||
      !_loads((tls) => tls.usePrivateKeyBytes(utf8.encode(pem)))) {
    throw badArgument(
      fn,
      'privateKeyPem',
      _rule,
      'privateKeyPem must be a key in PEM, not encrypted',
    );
  }
}

/// The TLS that shows the certificate of the company, from memory. It trusts
/// only [serverCaPem], or the roots of the platform when that is null. It
/// always checks the certificate and the host name of the server.
SecurityContext tlsOf(
  String fn,
  String certificatePem,
  String privateKeyPem,
  String? serverCaPem,
) {
  final tls = SecurityContext(withTrustedRoots: serverCaPem == null);
  if (serverCaPem != null) {
    tls.setTrustedCertificatesBytes(utf8.encode(serverCaPem));
  }
  final certificates = utf8.encode(certificatePem);
  if (!_loads((_) => tls.useCertificateChainBytes(certificates))) {
    throw badArgument(
      fn,
      'certificatePem',
      _rule,
      'certificatePem has a certificate that the TLS refuses',
    );
  }
  if (!_loads((_) => tls.usePrivateKeyBytes(utf8.encode(privateKeyPem)))) {
    throw badArgument(
      fn,
      'privateKeyPem',
      _rule,
      'privateKeyPem is not the key of certificatePem',
    );
  }
  return tls;
}

/// Whether each block of [pem] starts a line and ends. The reader skips one
/// that does not, and a chain would go without it.
bool _hasWholeBlocks(String pem) {
  final begun = '-----BEGIN '.allMatches(pem).length;
  return begun == _beginLine.allMatches(pem).length &&
      begun == '-----END '.allMatches(pem).length;
}

/// Whether [load] works, on a new context. Its error is dropped: it may quote
/// the text (receivedInvoice.R10).
bool _loads(void Function(SecurityContext) load) {
  _forgetErrors();
  try {
    load(SecurityContext());
    return true;
  } on Object {
    return false;
  } finally {
    _forgetErrors();
  }
}

/// When the SDK finds no key in a text it leaves the error of its TLS library
/// behind, and the next good certificate of any context fails with it. This
/// call fails, and takes it away.
void _forgetErrors() {
  try {
    SecurityContext().setTrustedCertificatesBytes(const []);
  } on TlsException {
    return;
  }
}
