// Every person, client, code and key here is invented, and the keys are new in
// each run.
import 'dart:convert';

import 'package:brasil_interface_apis/govbr.dart';
import 'package:brasil_interface_apis/src/http.dart' show mebibyte;
import 'package:crypto/crypto.dart';
import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart' show JWTAlgorithm;
import 'package:test/test.dart';

import 'govbr_support.dart';

const (ErrorKind, String, String?) _badToken = (
  ErrorKind.upstream,
  'govbr.R6',
  null,
);

void main() {
  late final key = newKey(2048);
  late final other = newKey(2048);
  late FakeGovbr server;

  Future<(ErrorKind, String, String?)> refusal() =>
      refusalOf(() => exchangeCode(exchange(server.issuer)));

  setUp(() async {
    server = await FakeGovbr.start();
    server
      ..jwk = answer(
        jsonEncode({
          'keys': [key.jwk],
        }),
      )
      ..give(signed(claims(server.issuer), key));
  });

  group('authorizationUrl', () {
    test('builds the production address, with the challenge only', () {
      final text = authorizationUrl(authorization());
      final url = Uri.parse(text);
      expect(url.origin + url.path, 'https://sso.acesso.gov.br/authorize');
      final hash = sha256.convert(utf8.encode(inventedVerifier)).bytes;
      expect(url.queryParameters, {
        'response_type': 'code',
        'client_id': client,
        'scope':
            'openid email profile govbr_confiabilidades '
            'govbr_confiabilidades_idtoken',
        'redirect_uri': 'https://app.example/back?a=1&b=2',
        'nonce': 'nonce-1',
        'state': 'state-1',
        'code_challenge': base64Url.encode(hash).replaceAll('=', ''),
        'code_challenge_method': 'S256',
      });
      expect(text, isNot(contains(inventedVerifier)));
    });

    test('computes the challenge of RFC 7636, appendix B', () {
      const verifier = 'dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk';
      expect(
        authorizationUrl(authorization(codeVerifier: verifier)),
        contains('code_challenge=E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM&'),
      );
    });

    for (final (given, root) in [
      (stagingIssuer, stagingIssuer),
      ('https://sso.staging.acesso.gov.br', stagingIssuer),
      ('http://127.0.0.1:8080', 'http://127.0.0.1:8080/'),
    ]) {
      test('takes the issuer $given', () {
        final url = authorizationUrl(authorization(issuer: given));
        expect(url, startsWith('${root}authorize?'));
      });
    }

    for (final given in [
      '',
      'http://sso.acesso.gov.br/',
      'https://sso.acesso.gov.br//',
      'https://sso.acesso.gov.br/\n',
      'https://sso.acesso.gov.br.evil.example/',
      'https://user@sso.acesso.gov.br/',
      'http://localhost:8080/',
      'http://127.0.0.1/',
      'http://127.0.0.1:0/',
      'http://127.0.0.1:65536/',
      'http://127.0.0.1:8080@evil.example/',
      'http://127.0.0.1:8080/x/',
      'https://127.0.0.1:8080/',
    ]) {
      test('refuses the issuer ${jsonEncode(given)}', () async {
        expect(
          await refusalOf(
            () async => authorizationUrl(authorization(issuer: given)),
          ),
          (ErrorKind.invalidArgument, 'govbr.R1', 'issuer'),
        );
      });
    }

    for (final (request, rule, field) in [
      (authorization(clientId: ' '), 'govbr.R2', 'clientId'),
      (authorization(redirectUri: ''), 'govbr.R2', 'redirectUri'),
      (authorization(state: ''), 'govbr.R2', 'state'),
      (authorization(nonce: ''), 'govbr.R2', 'nonce'),
      (authorization(scope: 'email openid2'), 'govbr.R2', 'scope'),
      (authorization(codeVerifier: 'a' * 42), 'govbr.R3', 'codeVerifier'),
      (authorization(codeVerifier: 'a' * 129), 'govbr.R3', 'codeVerifier'),
      (authorization(codeVerifier: '${'a' * 43}+'), 'govbr.R3', 'codeVerifier'),
      (
        authorization(codeVerifier: '${'a' * 43}\n'),
        'govbr.R3',
        'codeVerifier',
      ),
    ]) {
      test('refuses a bad $field', () async {
        expect(await refusalOf(() async => authorizationUrl(request)), (
          ErrorKind.invalidArgument,
          rule,
          field,
        ));
      });
    }
  });

  test('the printed form of a request hides its values (govbr.R8)', () {
    final shown = '${authorization()} ${exchange(productionIssuer)}';
    expect(secrets.where(shown.contains), isEmpty);
  });

  group('exchangeCode', () {
    test('sends the code once and returns who logged in', () async {
      final exp = now() + 60;
      server.give(
        signed(
          claims(server.issuer, {
            'exp': exp,
            'nbf': now() - 1,
            'azp': client,
            'aud': ['another', client],
            'name': 'Pessoa Inventada',
            'email': 'pessoa@example.com',
            'email_verified': 'true',
            'amr': ['passwd', 'captcha'],
            'reliability_info': {'level': 'gold'},
          }),
          key,
        ),
      );
      final noSlash = server.issuer.substring(0, server.issuer.length - 1);
      final session = await exchangeCode(exchange(noSlash));
      expect(session.sub, idClaim);
      expect(session.issuer, server.issuer);
      expect(session.expiresAt, exp);
      expect(session.name, 'Pessoa Inventada');
      expect(session.email, 'pessoa@example.com');
      expect(session.emailVerified, isTrue);
      expect(session.amr, ['passwd', 'captcha']);
      expect(session.level, 'gold');

      expect(server.requests.map((r) => r.line), ['POST /token', 'GET /jwk']);
      final [token, jwk] = server.requests;
      final basic = base64.encode(utf8.encode('$client:invented-secret'));
      expect(token.headers.value('authorization'), 'Basic $basic');
      expect(
        token.headers.value('content-type'),
        'application/x-www-form-urlencoded',
      );
      expect(jwk.headers.value('authorization'), isNull);
      expect(Uri.splitQueryString(token.body), {
        'grant_type': 'authorization_code',
        'code': 'invented-code',
        'redirect_uri': 'https://app.example/back',
        'code_verifier': inventedVerifier,
      });
    });

    for (final (change, verified, level)
        in <(Map<String, Object?>, bool?, String?)>[
          ({}, null, null),
          ({'email_verified': false}, false, null),
          ({'email_verified': 'false'}, false, null),
          ({'email_verified': true}, true, null),
          (
            {
              'email_verified': 1,
              'name': 1,
              'email': null,
              'amr': [1],
              'reliability_info': null,
            },
            null,
            null,
          ),
          (
            {
              'amr': 'passwd',
              'reliability_info': {'level': 'silver'},
            },
            null,
            'silver',
          ),
        ]) {
      test('reads the optional claims of $change', () async {
        server.give(signed(claims(server.issuer, change), key));
        final session = await exchangeCode(exchange(server.issuer));
        expect(session.emailVerified, verified);
        expect(session.level, level);
        expect([session.name, session.email, session.amr], [null, null, null]);
      });
    }

    for (final (change, kind, rule, field) in [
      ({'state': 'state-2'}, ErrorKind.invalidInput, 'govbr.R4', 'state'),
      for (final name in [
        'clientId',
        'clientSecret',
        'redirectUri',
        'code',
        'state',
        'expectedState',
        'expectedNonce',
      ])
        ({name: ''}, ErrorKind.invalidArgument, 'govbr.R4', name),
      (
        {'codeVerifier': 'short'},
        ErrorKind.invalidArgument,
        'govbr.R3',
        'codeVerifier',
      ),
    ]) {
      test('refuses $change before any request', () async {
        expect(
          await refusalOf(() => exchangeCode(exchange(server.issuer, change))),
          (kind, rule, field),
        );
        expect(server.requests, isEmpty);
      });
    }

    for (final (name, change) in <(String, Map<String, Object?>)>[
      ('wrong nonce', {'nonce': 'nonce-2'}),
      ('null nonce', {'nonce': null}),
      ('wrong audience', {'aud': 'another'}),
      (
        'audience list without the client',
        {
          'aud': ['another'],
        },
      ),
      ('null audience', {'aud': null}),
      ('wrong azp', {'azp': 'another'}),
      ('null azp', {'azp': null}),
      ('wrong issuer', {'iss': 'https://evil.example/'}),
      ('expired', {'exp': now() - 1}),
      ('exp as text', {'exp': '${now() + 600}'}),
      ('null exp', {'exp': null}),
      ('not valid yet', {'nbf': now() + 600}),
      ('nbf as text', {'nbf': '0'}),
      ('null sub', {'sub': null}),
      ('blank sub', {'sub': ' '}),
      ('sub as a number', {'sub': 191}),
    ]) {
      test('refuses a token with a bad claim: $name', () async {
        server.give(signed(claims(server.issuer, change), key));
        expect(await refusal(), _badToken);
      });
    }

    for (final name in ['exp', 'sub', 'nonce', 'aud', 'iss']) {
      test('refuses a token with no $name', () async {
        server.give(signed(claims(server.issuer)..remove(name), key));
        expect(await refusal(), _badToken);
      });
    }

    test('refuses an issuer without its slash, and an exp of now', () async {
      final noSlash = server.issuer.substring(0, server.issuer.length - 1);
      server.give(signed(claims(noSlash), key));
      expect(await refusal(), _badToken);
      server.give(signed(claims(server.issuer, {'exp': now()}), key));
      expect(await refusal(), _badToken);
    });

    for (final (name, make)
        in <(String, String Function(Map<String, Object?>))>[
          (
            'alg none',
            (c) => '${part({'alg': 'none', 'kid': 'rsa1'})}.${part(c)}.',
          ),
          (
            'HS256 with the public key as the secret',
            (c) => signedWithSecret(c, key.jwk['n']! as String),
          ),
          (
            'RS512',
            (c) => signed(
              c,
              key,
              header: {'alg': 'RS512'},
              algorithm: JWTAlgorithm.RS512,
            ),
          ),
          (
            'PS256',
            (c) => signed(
              c,
              key,
              header: {'alg': 'PS256'},
              algorithm: JWTAlgorithm.PS256,
            ),
          ),
          (
            'RS512 in the header only',
            (c) => signed(c, key, header: {'alg': 'RS512'}),
          ),
          (
            'an alg that is not text',
            (c) => signed(c, key, header: {'alg': 1}),
          ),
          ('unknown kid', (c) => signed(c, key, header: {'kid': 'rsa2'})),
          ('null kid', (c) => signed(c, key, header: {'kid': null})),
          (
            'a crit extension',
            (c) => signed(
              c,
              key,
              header: {
                'crit': ['x'],
                'x': 1,
              },
            ),
          ),
          ('another key', (c) => signed(c, other)),
          (
            'a key inside the token',
            (c) => signed(c, other, header: {'jwk': other.jwk}),
          ),
          (
            'a key address inside the token',
            (c) => signed(
              c,
              other,
              header: {'jku': '${c['iss']}evil', 'x5u': '${c['iss']}evil'},
            ),
          ),
          (
            'changed claims',
            (c) {
              final [head, _, signature] = signed(c, key).split('.');
              return '$head.${part({...c, 'sub': '00000000272'})}.$signature';
            },
          ),
          ('claims that are not an object', (_) => signed([], key)),
          ('a header that is not an object', (c) => '${part([])}.${part(c)}.x'),
          ('not a token', (_) => 'x'),
        ]) {
      test('refuses a token with $name', () async {
        server.give(make(claims(server.issuer)));
        expect(await refusal(), _badToken);
        expect(server.requests.map((r) => r.line), ['POST /token', 'GET /jwk']);
      });
    }

    test('refuses a token whose header has no kid', () async {
      final input = '${part({'alg': 'RS256'})}.${part(claims(server.issuer))}';
      final signature = JWTAlgorithm.RS256.sign(
        key.private,
        utf8.encode(input),
      );
      server.give('$input.${base64Url.encode(signature)}');
      expect(await refusal(), _badToken);
    });

    test('refuses an RSA key under 2048 bits', () async {
      final weak = newKey(1024);
      server
        ..give(signed(claims(server.issuer), weak))
        ..jwk = answer(
          jsonEncode({
            'keys': [weak.jwk],
          }),
        );
      expect(await refusal(), _badToken);
    });

    // With the exponent 1, the padded hash is its own signature.
    test('refuses an RSA key whose exponent is 1', () async {
      final input = signed(
        claims(server.issuer),
        key,
      ).split('.').take(2).join('.');
      const prefix = [
        0x30, 0x31, 0x30, 0x0d, 0x06, 0x09, 0x60, 0x86, 0x48, 0x01, //
        0x65, 0x03, 0x04, 0x02, 0x01, 0x05, 0x00, 0x04, 0x20, //
      ];
      final padded = [
        0,
        1,
        ...List.filled(202, 0xff),
        0,
        ...prefix,
        ...sha256.convert(utf8.encode(input)).bytes,
      ];
      server
        ..give('$input.${base64Url.encode(padded).replaceAll('=', '')}')
        ..jwk = answer(
          jsonEncode({
            'keys': [
              {...key.jwk, 'e': 'AQ'},
            ],
          }),
        );
      expect(await refusal(), _badToken);
    });

    test('refuses a key list with no single good key', () async {
      for (final keys in <Object?>[
        null,
        1,
        [1],
        [key.jwk, other.jwk],
        [
          {...key.jwk, 'n': 1},
        ],
        [
          {...key.jwk, 'n': '!'},
        ],
        [
          {...key.jwk, 'use': 'enc'},
        ],
        [
          {...key.jwk, 'alg': 'RS512'},
        ],
        [
          {'kty': 'oct', 'kid': 'rsa1', 'k': 'AAAA'},
        ],
      ]) {
        server.jwk = answer(jsonEncode({'keys': keys}));
        expect(await refusal(), _badToken, reason: '$keys');
      }
    });

    for (final (status, kind, rule, field) in [
      (400, ErrorKind.invalidInput, 'govbr.R5', 'code'),
      (401, ErrorKind.auth, 'govbr.R5', null),
      (403, ErrorKind.auth, 'govbr.R5', null),
      (404, ErrorKind.upstream, 'govbr.R5', null),
      (429, ErrorKind.rateLimited, 'C-ERR-2', null),
      (503, ErrorKind.upstream, 'govbr.R5', null),
      (201, ErrorKind.upstream, 'govbr.R5', null),
      (307, ErrorKind.upstream, 'govbr.R5', null),
    ]) {
      test('maps HTTP $status, with no retry and no redirect', () async {
        server.token = answer(
          '',
          status: status,
          headers: {if (status == 307) 'location': '${server.issuer}elsewhere'},
        );
        expect(await refusal(), (kind, rule, field));
        expect(server.requests, hasLength(1));
      });
    }

    for (final body in [
      '',
      'null',
      '[]',
      '{}',
      '{"id_token":1}',
      r'{"id_token":"x","y":"\ud800"}', // DEC-801
    ]) {
      test('refuses the token reply ${jsonEncode(body)}', () async {
        server.token = answer(body);
        expect(await refusal(), (ErrorKind.upstream, 'govbr.R5', null));
      });
    }

    test('refuses a reply over 1 MiB', () async {
      server.token = answer(' ' * (mebibyte + 1));
      expect(await refusal(), (ErrorKind.upstream, 'C-ERR-2', null));
    });

    test('raises upstream when the key address fails', () async {
      server.jwk = answer('', status: 500);
      expect(await refusal(), (ErrorKind.upstream, 'govbr.R5', null));
    });

    test('raises network, timeout, and an error for a bad timeout', () async {
      expect(
        await refusalOf(() => exchangeCode(exchange('http://127.0.0.1:1/'))),
        (ErrorKind.network, 'C-ERR-2', null),
      );
      server.token = null;
      for (final (timeout, expected) in [
        (
          const Duration(milliseconds: 200),
          (ErrorKind.timeout, 'C-ERR-2', null),
        ),
        (Duration.zero, (ErrorKind.invalidArgument, 'C-NET-2', 'timeout')),
      ]) {
        expect(
          await refusalOf(
            () => exchangeCode(exchange(server.issuer), timeout: timeout),
          ),
          expected,
        );
      }
    });
  });
}
