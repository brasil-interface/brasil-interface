// The keys, the ID tokens and the local server of the gov.br login tests.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:brasil_interface_apis/govbr.dart';
import 'package:crypto/crypto.dart';
import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:pointycastle/export.dart' as pc;
import 'package:test/test.dart';

import 'http_support.dart' show failure;

/// The client id of the tests. Invented, as is everything here.
const client = 'test-client.example';

/// The `sub` of the tests.
const idClaim = '00000000191';

/// A reply of the local server.
typedef Answer = ({int status, String body, Map<String, String> headers});

/// A new RSA key: its private part, and its public part as a JWK.
typedef Key = ({RSAPrivateKey private, Map<String, Object?> jwk});

/// Makes an RSA key of [bits] bits, new in each run.
Key newKey(int bits) {
  final seed = Random.secure();
  final random = pc.FortunaRandom()
    ..seed(
      pc.KeyParameter(
        Uint8List.fromList([for (var i = 0; i < 32; i++) seed.nextInt(256)]),
      ),
    );
  final generator = pc.RSAKeyGenerator()
    ..init(
      pc.ParametersWithRandom(
        pc.RSAKeyGeneratorParameters(BigInt.from(65537), bits, 64),
        random,
      ),
    );
  final pair = generator.generateKeyPair();
  return (
    private: RSAPrivateKey.raw(pair.privateKey),
    jwk: RSAPublicKey.raw(pair.publicKey)
        .toJWK(keyID: 'rsa1', algorithm: JWTAlgorithm.RS256),
  );
}

/// Seconds since 1970.
int now() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

/// The claims of a good token of [issuer], with [change].
Map<String, Object?> claims(
  String issuer, [
  Map<String, Object?> change = const {},
]) => {
  'iss': issuer,
  'aud': client,
  'sub': idClaim,
  'nonce': 'nonce-1',
  'exp': now() + 60,
  ...change,
};

String _b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

/// The JSON of [value], as a part of a token.
String part(Object? value) => _b64(utf8.encode(jsonEncode(value)));

/// A token of [payload] signed with [key], whose header is changed by
/// [header]. The signature is made with [algorithm], whatever the header says.
String signed(
  Object? payload,
  Key key, {
  Map<String, Object?> header = const {},
  JWTAlgorithm algorithm = JWTAlgorithm.RS256,
}) {
  final head = part({'alg': 'RS256', 'kid': 'rsa1', ...header});
  final input = '$head.${part(payload)}';
  return '$input.${_b64(algorithm.sign(key.private, utf8.encode(input)))}';
}

/// A token signed with HS256 and [secret].
String signedWithSecret(Object? payload, String secret) {
  final input = '${part({'alg': 'HS256', 'kid': 'rsa1'})}.${part(payload)}';
  final mac = Hmac(sha256, utf8.encode(secret)).convert(utf8.encode(input));
  return '$input.${_b64(mac.bytes)}';
}

/// The stand-in for gov.br: it answers `/token` with [token] and `/jwk` with
/// [jwk], and keeps what it got.
final class FakeGovbr {
  new _(this._server);

  final HttpServer _server;

  /// Each request: its method and path, its headers and its body.
  final List<({String line, HttpHeaders headers, String body})> requests = [];

  /// The reply of `/token`. None is sent while it is null.
  Answer? token;

  /// The reply of `/jwk`.
  Answer jwk = answer('');

  /// The issuer name, with its slash.
  String get issuer => 'http://127.0.0.1:${_server.port}/';

  /// Answers `/token` with this ID token.
  void give(Object? idToken) =>
      token = answer(jsonEncode({'access_token': 'x', 'id_token': idToken}));

  /// Starts a server that ends with the test.
  static Future<FakeGovbr> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final fake = FakeGovbr._(server);
    server.listen((request) => unawaited(fake._answer(request)));
    return fake;
  }

  Future<void> _answer(HttpRequest request) async {
    requests.add((
      line: '${request.method} ${request.uri}',
      headers: request.headers,
      body: await utf8.decodeStream(request),
    ));
    final reply = request.uri.path == '/jwk' ? jwk : token;
    if (reply == null) return;
    request.response.statusCode = reply.status;
    reply.headers.forEach(request.response.headers.set);
    request.response.write(reply.body);
    await request.response.close();
  }
}

/// A reply with [body].
Answer answer(
  String body, {
  int status = 200,
  Map<String, String> headers = const {},
}) => (status: status, body: body, headers: headers);

/// The code verifier of the tests.
const inventedVerifier = 'invented-verifier-0123456789-0123456789-abcdef';

/// What no error and no printed request may show.
const List<String> secrets = [
  'invented-secret',
  'invented-code',
  inventedVerifier,
  'state-1',
  'nonce-1',
  idClaim,
  'eyJ',
];

/// A good request, with the given changes.
AuthorizationRequest authorization({
  String clientId = client,
  String redirectUri = 'https://app.example/back?a=1&b=2',
  String state = 'state-1',
  String nonce = 'nonce-1',
  String codeVerifier = inventedVerifier,
  String scope = defaultScope,
  String issuer = productionIssuer,
}) => AuthorizationRequest(
  clientId: clientId,
  redirectUri: redirectUri,
  state: state,
  nonce: nonce,
  codeVerifier: codeVerifier,
  scope: scope,
  issuer: issuer,
);

/// A good request to [issuer], with the values of [change] by field name.
ExchangeRequest exchange(
  String issuer, [
  Map<String, String> change = const {},
]) => ExchangeRequest(
  clientId: change['clientId'] ?? client,
  clientSecret: change['clientSecret'] ?? 'invented-secret',
  redirectUri: change['redirectUri'] ?? 'https://app.example/back',
  code: change['code'] ?? 'invented-code',
  state: change['state'] ?? 'state-1',
  expectedState: change['expectedState'] ?? 'state-1',
  expectedNonce: change['expectedNonce'] ?? 'nonce-1',
  codeVerifier: change['codeVerifier'] ?? inventedVerifier,
  issuer: issuer,
);

/// Kind, rule and field of the error, after a check that nothing secret is in
/// it (govbr.R8).
Future<(ErrorKind, String, String?)> refusalOf(
  Future<Object?> Function() run,
) async {
  final error = await failure(run());
  final shown = '$error ${error.message} ${error.field}';
  expect(secrets.where(shown.contains), isEmpty);
  return (error.kind, error.rule, error.field);
}

/// The padded SHA-256 of [input] (RFC 8017, section 9.2) in base64url: its own
/// signature with a 2,048-bit key whose exponent is 1.
String paddedHash(String input) {
  const prefix = [
    0x30, 0x31, 0x30, 0x0d, 0x06, 0x09, 0x60, 0x86, 0x48, 0x01, //
    0x65, 0x03, 0x04, 0x02, 0x01, 0x05, 0x00, 0x04, 0x20, //
  ];
  final hash = sha256.convert(utf8.encode(input)).bytes;
  final padded = [0, 1, ...List.filled(202, 0xff), 0, ...prefix, ...hash];
  return base64Url.encode(padded).replaceAll('=', '');
}
