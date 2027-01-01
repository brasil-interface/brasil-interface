/// gov.br Login Único (govbr.R1 to R8), for public bodies only: a production
/// credential needs an official government domain.
library;

import 'dart:convert';

import 'package:brasil_interface_apis/src/errors.dart';
import 'package:brasil_interface_apis/src/http.dart';
import 'package:brasil_interface_apis/src/text.dart';
import 'package:crypto/crypto.dart';
import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';

export 'package:brasil_interface_apis/src/errors.dart'
    show BrasilInterfaceApiException, ErrorKind;

/// The issuer of real logins (govbr.R1).
const String productionIssuer = 'https://sso.acesso.gov.br/';

/// The issuer of the gov.br test environment (govbr.R1).
const String stagingIssuer = 'https://sso.staging.acesso.gov.br/';

/// The scope of a request that names none (govbr.R2).
const String defaultScope =
    'openid email profile govbr_confiabilidades govbr_confiabilidades_idtoken';

/// What [authorizationUrl] needs. Its printed form shows no value (govbr.R8).
final class AuthorizationRequest {
  /// Creates a request.
  const new({
    required this.clientId,
    required this.redirectUri,
    required this.state,
    required this.nonce,
    required this.codeVerifier,
    this.scope = defaultScope,
    this.issuer = productionIssuer,
  });

  /// The client id that gov.br gave.
  final String clientId;

  /// The address gov.br sends the user back to.
  final String redirectUri;

  /// New and random for each login. Keep it in the user's session.
  final String state;

  /// New and random for each login. Keep it in the user's session.
  final String nonce;

  /// New and random for each login, 43 to 128 characters (govbr.R3). Keep it in
  /// the user's session.
  final String codeVerifier;

  /// The scope. Must include `openid`.
  final String scope;

  /// [productionIssuer], [stagingIssuer], or `http://127.0.0.1:<port>/` for the
  /// fake server.
  final String issuer;
}

/// What [exchangeCode] needs. Its printed form shows no value (govbr.R8).
final class ExchangeRequest {
  /// Creates a request.
  const new({
    required this.clientId,
    required this.clientSecret,
    required this.redirectUri,
    required this.code,
    required this.state,
    required this.expectedState,
    required this.expectedNonce,
    required this.codeVerifier,
    this.issuer = productionIssuer,
  });

  /// The client id that gov.br gave.
  final String clientId;

  /// The client secret that gov.br gave.
  final String clientSecret;

  /// The same address as in [AuthorizationRequest.redirectUri].
  final String redirectUri;

  /// The `code` that came back to [redirectUri].
  final String code;

  /// The `state` that came back to [redirectUri].
  final String state;

  /// The `state` kept in the user's session.
  final String expectedState;

  /// The `nonce` kept in the user's session.
  final String expectedNonce;

  /// The code verifier kept in the user's session.
  final String codeVerifier;

  /// As in [AuthorizationRequest.issuer].
  final String issuer;
}

/// Who logged in (govbr.R7). A value that gov.br did not send is null.
final class GovbrSession {
  /// Creates a session.
  const new({
    required this.sub,
    required this.issuer,
    required this.expiresAt,
    required this.name,
    required this.email,
    required this.emailVerified,
    required this.amr,
    required this.level,
  });

  /// The CPF, as gov.br sent it.
  final String sub;

  /// The issuer, with its final slash.
  final String issuer;

  /// Seconds since 1970 when the ID token ends.
  final num expiresAt;

  /// The name.
  final String? name;

  /// The e-mail address.
  final String? email;

  /// Whether gov.br checked the e-mail address.
  final bool? emailVerified;

  /// How the user logged in, e.g. `passwd`.
  final List<String>? amr;

  /// The account level, e.g. `gold`.
  final String? level;
}

final RegExp _localIssuer = RegExp(r'^http://127\.0\.0\.1:([1-9][0-9]{0,4})/$');
final RegExp _verifier = RegExp(r'^[A-Za-z0-9\-._~]{43,128}$');

/// The issuer with its final slash (govbr.R1).
String _issuerOf(String fn, String given) {
  final issuer = given.endsWith('/') ? given : '$given/';
  final port = _localIssuer.firstMatch(issuer)?.group(1);
  if (issuer == productionIssuer ||
      issuer == stagingIssuer ||
      (port != null && int.parse(port) <= 65535)) {
    return issuer;
  }
  throw badArgument(
    fn,
    'issuer',
    'govbr.R1',
    'issuer must be a gov.br issuer or http://127.0.0.1:<port>/',
  );
}

void _requireTexts(String fn, String rule, Map<String, String> values) {
  for (final MapEntry(key: field, :value) in values.entries) {
    if (trim(value).isEmpty) {
      throw badArgument(fn, field, rule, '$field must not be blank');
    }
  }
}

void _requireVerifier(String fn, String verifier) {
  if (!_verifier.hasMatch(verifier)) {
    throw badArgument(
      fn,
      'codeVerifier',
      'govbr.R3',
      'codeVerifier must be 43 to 128 of A-Z a-z 0-9 - . _ ~',
    );
  }
}

/// The address of the gov.br login page, with PKCE (govbr.R2, R3).
String authorizationUrl(AuthorizationRequest request) {
  const fn = 'govbr.authorizationUrl';
  final issuer = _issuerOf(fn, request.issuer);
  _requireTexts(fn, 'govbr.R2', {
    'clientId': request.clientId,
    'redirectUri': request.redirectUri,
    'state': request.state,
    'nonce': request.nonce,
    'scope': request.scope,
  });
  if (!request.scope.split(' ').contains('openid')) {
    throw badArgument(fn, 'scope', 'govbr.R2', 'scope must include openid');
  }
  _requireVerifier(fn, request.codeVerifier);
  final digest = sha256.convert(ascii.encode(request.codeVerifier)).bytes;
  final query = Uri(
    queryParameters: {
      'response_type': 'code',
      'client_id': request.clientId,
      'scope': request.scope,
      'redirect_uri': request.redirectUri,
      'nonce': request.nonce,
      'state': request.state,
      'code_challenge': base64Url.encode(digest).replaceAll('=', ''),
      'code_challenge_method': 'S256',
    },
  ).query;
  return '${issuer}authorize?$query';
}

/// Trades the code for the ID token (govbr.R5), checks the token (govbr.R6) and
/// returns who logged in. [timeout] is for each of the two requests.
Future<GovbrSession> exchangeCode(
  ExchangeRequest request, {
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  const fn = 'govbr.exchangeCode';
  final issuer = _issuerOf(fn, request.issuer);
  _requireTexts(fn, 'govbr.R4', {
    'clientId': request.clientId,
    'clientSecret': request.clientSecret,
    'redirectUri': request.redirectUri,
    'code': request.code,
    'state': request.state,
    'expectedState': request.expectedState,
    'expectedNonce': request.expectedNonce,
  });
  _requireVerifier(fn, request.codeVerifier);
  final client = clientOf(fn, issuer, timeout: timeout, userAgent: userAgent);
  if (request.state != request.expectedState) {
    throw badInput(
      fn,
      'state',
      'govbr.R4',
      'state is not the one of this session',
    );
  }
  final token = await _tokenOf(client, request);
  final keys = _objectOf(fn, await _send(client, '/jwk'));
  final claims = _claimsOf(token, keys, issuer, request);
  if (claims == null) {
    throw _refused(fn, 'govbr.R6', 'the id_token did not pass the checks');
  }
  return _sessionOf(claims, issuer);
}

BrasilInterfaceApiException _refused(
  String fn,
  String rule,
  String what, {
  ErrorKind kind = ErrorKind.upstream,
}) => BrasilInterfaceApiException(kind, fn, '$fn: $what', rule: rule);

/// One request, whose reply has at most 1 MiB (govbr.R5).
Future<Reply> _send(Client client, String path, {Post? post}) =>
    request(client, path, post: post, maxBody: mebibyte, hasSecret: true);

/// The ID token that gov.br gives for the code. A code works once, so there is
/// no retry (govbr.R5).
Future<String> _tokenOf(Client client, ExchangeRequest request) async {
  final fn = client.fn;
  final basic = base64.encode(
    utf8.encode('${request.clientId}:${request.clientSecret}'),
  );
  final form = Uri(
    queryParameters: {
      'grant_type': 'authorization_code',
      'code': request.code,
      'redirect_uri': request.redirectUri,
      'code_verifier': request.codeVerifier,
    },
  ).query;
  final reply = await _send(
    client,
    '/token',
    post: (
      headers: {
        'authorization': 'Basic $basic',
        'content-type': 'application/x-www-form-urlencoded',
      },
      body: form,
    ),
  );
  if (reply.status == 400) {
    throw badInput(fn, 'code', 'govbr.R5', 'gov.br refused the code');
  }
  if (reply.status == 401 || reply.status == 403) {
    throw _refused(
      fn,
      'govbr.R5',
      'HTTP ${reply.status}',
      kind: ErrorKind.auth,
    );
  }
  final token = _objectOf(fn, reply)['id_token'];
  if (token is! String) {
    throw _refused(fn, 'govbr.R5', 'the reply has no id_token');
  }
  return token;
}

/// The JSON object of a 200 reply, else `upstream` (govbr.R5).
Map<String, Object?> _objectOf(String fn, Reply reply) {
  if (reply.status != 200) {
    throw _refused(fn, 'govbr.R5', 'HTTP ${reply.status}');
  }
  final body = jsonOf(reply.text);
  if (body is! Map<String, Object?>) {
    throw _refused(fn, 'govbr.R5', 'the reply is not a JSON object');
  }
  return body;
}

/// The claims of a token that passes every check of govbr.R6, else null. The
/// errors of the library can carry the claims, so none goes on (govbr.R8).
Map<String, Object?>? _claimsOf(
  String token,
  Map<String, Object?> keys,
  String issuer,
  ExchangeRequest request,
) {
  // JWT.verify takes the algorithm from the token, so the header is checked
  // before it. `crit` lists what a reader must understand (RFC 7515, section
  // 4.1.11), and the library ignores it: no extension is understood here.
  final header = JWT.tryDecode(token)?.header;
  if (header == null ||
      header['alg'] != 'RS256' ||
      header.containsKey('crit')) {
    return null;
  }
  final key = _keyNamed(keys, header['kid']);
  if (key == null) return null;
  // The library wants a `typ` that gov.br need not send, and lets a token with
  // no `exp` pass: the claims are checked below.
  final claims = JWT
      .tryVerify(
        token,
        key,
        checkHeaderType: false,
        checkExpiresIn: false,
        checkNotBefore: false,
      )
      ?.payload;
  return claims is Map<String, Object?> && _claimsPass(claims, issuer, request)
      ? claims
      : null;
}

/// The RSA signature key of the `jwk` reply with this [kid], of at least 2,048
/// bits and an exponent of 3 or more, or null when there is not exactly one.
RSAPublicKey? _keyNamed(Map<String, Object?> keys, Object? kid) {
  final list = keys['keys'];
  if (kid is! String || list is! List<Object?>) return null;
  final named = [
    for (final jwk in list)
      if (jwk
          case {
            'kid': final id,
            'kty': 'RSA',
            'n': final String n,
            'e': final String e,
          }
          when id == kid &&
              (jwk['use'] ?? 'sig') == 'sig' &&
              (jwk['alg'] ?? 'RS256') == 'RS256')
        {'kty': 'RSA', 'n': n, 'e': e},
  ];
  if (named.length != 1) return null;
  try {
    final key = JWTKey.fromJWK(named.single) as RSAPublicKey;
    final strong =
        key.key.modulus!.bitLength >= 2048 &&
        key.key.publicExponent! >= BigInt.from(3);
    return strong ? key : null;
  } on FormatException {
    return null; // `n` or `e` is not base64url
  }
}

/// The claim checks of govbr.R6, with no clock tolerance.
bool _claimsPass(
  Map<String, Object?> claims,
  String issuer,
  ExchangeRequest request,
) {
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final aud = claims['aud'];
  final exp = claims['exp'];
  final sub = claims['sub'];
  final nbf = claims.containsKey('nbf') ? claims['nbf'] : 0;
  final azp = claims.containsKey('azp') ? claims['azp'] : request.clientId;
  return claims['iss'] == issuer &&
      (aud is List<Object?>
          ? aud.contains(request.clientId)
          : aud == request.clientId) &&
      azp == request.clientId &&
      claims['nonce'] == request.expectedNonce &&
      exp is num &&
      exp.isFinite &&
      exp > now &&
      nbf is num &&
      nbf <= now &&
      sub is String &&
      trim(sub).isNotEmpty;
}

T? _orNull<T>(Object? value) => value is T ? value : null;

GovbrSession _sessionOf(Map<String, Object?> claims, String issuer) {
  final amr = claims['amr'];
  final reliability = claims['reliability_info'];
  return GovbrSession(
    sub: claims['sub']! as String,
    issuer: issuer,
    expiresAt: claims['exp']! as num,
    name: _orNull<String>(claims['name']),
    email: _orNull<String>(claims['email']),
    // The guide shows the text "true" where OpenID Connect has a boolean
    // (govbr.R7).
    emailVerified: switch (claims['email_verified']) {
      true || 'true' => true,
      false || 'false' => false,
      _ => null,
    },
    amr: amr is List<Object?> && amr.every((way) => way is String)
        ? amr.cast<String>()
        : null,
    level: reliability is Map<String, Object?>
        ? _orNull<String>(reliability['level'])
        : null,
  );
}
