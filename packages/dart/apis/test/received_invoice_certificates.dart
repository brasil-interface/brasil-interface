// The certificates and keys of the received-invoice tests. Every one is
// invented, and made at each run.
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

/// The name of the invented company.
const company = 'EMPRESA INVENTADA:12ABC34501DE35';

final Random _random = Random.secure();

/// This many random bytes.
Uint8List randomBytes(int count) =>
    Uint8List.fromList([for (var i = 0; i < count; i++) _random.nextInt(256)]);

SecureRandom _generatorRandom() =>
    FortunaRandom()..seed(KeyParameter(randomBytes(32)));

/// A DER value: its tag, and its parts one after the other.
List<int> _der(int tag, List<List<int>> parts) {
  final body = [for (final part in parts) ...part];
  final size = body.length;
  return [
    tag,
    if (size < 128) size,
    if (size >= 128 && size < 256) ...[0x81, size],
    if (size >= 256) ...[0x82, size >> 8, size & 255],
    ...body,
  ];
}

List<int> _sequence(List<List<int>> parts) => _der(0x30, parts);
List<int> _bits(List<int> body) => _der(0x03, [
  const [0],
  body,
]);
List<int> _octets(List<int> body) => _der(0x04, [body]);
List<int> _utf8(int tag, String text) => _der(tag, [utf8.encode(text)]);

/// An unsigned number, in [size] bytes when given.
List<int> _bytesOf(BigInt value, [int? size]) {
  final hex = value.toRadixString(16);
  final text = hex.padLeft(
    size == null ? hex.length + hex.length % 2 : size * 2,
    '0',
  );
  return [
    for (var i = 0; i < text.length; i += 2)
      int.parse(text.substring(i, i + 2), radix: 16),
  ];
}

List<int> _integer(BigInt value) {
  final bytes = _bytesOf(value);
  return _der(0x02, [
    if (bytes.first > 127) const [0],
    bytes,
  ]);
}

List<int> _small(int value) => _integer(BigInt.from(value));

const _null = [5, 0];
// Object identifiers, with their tag and size.
const _ecPublicKey = [6, 7, 0x2a, 0x86, 0x48, 0xce, 0x3d, 2, 1];
const _prime256v1 = [6, 8, 0x2a, 0x86, 0x48, 0xce, 0x3d, 3, 1, 7];
const _secp224r1 = [6, 5, 0x2b, 0x81, 4, 0, 0x21];
const _ecdsaSha256 = [6, 8, 0x2a, 0x86, 0x48, 0xce, 0x3d, 4, 3, 2];
const List<int> _pkcs1 = [6, 9, 0x2a, 0x86, 0x48, 0x86, 0xf7, 13, 1, 1];
const List<int> _pkcs5 = [6, 9, 0x2a, 0x86, 0x48, 0x86, 0xf7, 13, 1, 5];
const _hmacSha256 = [6, 8, 0x2a, 0x86, 0x48, 0x86, 0xf7, 13, 2, 9];
const _aes256Cbc = [6, 9, 0x60, 0x86, 0x48, 1, 0x65, 3, 4, 1, 42];

/// A PEM block of [label].
String pemOf(String label, List<int> der) {
  final text = base64.encode(der);
  final lines = [
    for (var i = 0; i < text.length; i += 64)
      text.substring(i, min(i + 64, text.length)),
  ];
  return '-----BEGIN $label-----\n${lines.join('\n')}\n-----END $label-----\n';
}

/// A new key.
sealed class TestKey {
  List<int> get _publicInfo;
  List<int> get _pkcs8;

  /// The format of its own algorithm, before PKCS 8.
  String get oldPem;

  /// PKCS 8, in PEM.
  String get pem => pemOf('PRIVATE KEY', _pkcs8);

  /// PKCS 8 with the first [from] (in hexadecimal) changed to [to].
  String changedPem(String from, String to) {
    final hex = [
      for (final byte in _pkcs8) byte.toRadixString(16).padLeft(2, '0'),
    ].join();
    final changed = hex.replaceFirst(from, to);
    if (changed == hex) throw StateError('$from is not there');
    return pemOf('PRIVATE KEY', _bytesOf(BigInt.parse(changed, radix: 16)));
  }

  /// The old form, encrypted with an empty password as openssl does it (RFC
  /// 1421). [after] goes at the end of its first line.
  String oldPemWithEmptyPassword(String after) {
    final iv = randomBytes(16);
    final salt = iv.sublist(0, 8);
    final first = MD5Digest().process(Uint8List.fromList(salt));
    final second = MD5Digest().process(Uint8List.fromList([...first, ...salt]));
    final cipher =
        PaddedBlockCipherImpl(PKCS7Padding(), CBCBlockCipher(AESEngine()))
          ..init(
            true,
            PaddedBlockCipherParameters<CipherParameters?, CipherParameters?>(
              ParametersWithIV(
                KeyParameter(Uint8List.fromList([...first, ...second])),
                Uint8List.fromList(iv),
              ),
              null,
            ),
          );
    final lines = oldPem.trim().split('\n');
    final der = base64.decode(lines.sublist(1, lines.length - 1).join());
    final hex = [for (final b in iv) b.toRadixString(16).padLeft(2, '0')];
    return pemOf('EC PRIVATE KEY', cipher.process(der)).replaceFirst(
      '\n',
      '$after\nProc-Type: 4,ENCRYPTED\n'
          'DEK-Info: AES-256-CBC,${hex.join().toUpperCase()}\n\n',
    );
  }

  /// PKCS 8 with a password: PBES2 with PBKDF2 and AES-256-CBC (RFC 8018).
  String encryptedPem(String password) {
    final salt = randomBytes(16);
    final iv = randomBytes(16);
    final derivator = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
      ..init(Pbkdf2Parameters(salt, 2048, 32));
    final cipher =
        PaddedBlockCipherImpl(PKCS7Padding(), CBCBlockCipher(AESEngine()))
          ..init(
            true,
            PaddedBlockCipherParameters<CipherParameters?, CipherParameters?>(
              ParametersWithIV(
                KeyParameter(derivator.process(utf8.encode(password))),
                iv,
              ),
              null,
            ),
          );
    final derivation = _sequence([
      const [..._pkcs5, 12],
      _sequence([
        _octets(salt),
        _small(2048),
        _sequence([_hmacSha256, _null]),
      ]),
    ]);
    return pemOf(
      'ENCRYPTED PRIVATE KEY',
      _sequence([
        _sequence([
          const [..._pkcs5, 13],
          _sequence([
            derivation,
            _sequence([_aes256Cbc, _octets(iv)]),
          ]),
        ]),
        _octets(cipher.process(Uint8List.fromList(_pkcs8))),
      ]),
    );
  }
}

/// A key of the curve P-256, or of P-224.
final class EcKey extends TestKey {
  /// Makes a key.
  new({this.isP224 = false}) {
    final generator = ECKeyGenerator()
      ..init(
        ParametersWithRandom(
          ECKeyGeneratorParameters(
            isP224 ? ECCurve_secp224r1() : ECCurve_secp256r1(),
          ),
          _generatorRandom(),
        ),
      );
    final pair = generator.generateKeyPair();
    _private = pair.privateKey;
    _point = pair.publicKey.Q!.getEncoded(false);
  }

  /// Whether it is of P-224, which browsers do not take.
  final bool isP224;
  late final ECPrivateKey _private;
  late final List<int> _point;

  List<int> get _curve => isP224 ? _secp224r1 : _prime256v1;

  @override
  List<int> get _publicInfo => _sequence([
    _sequence([_ecPublicKey, _curve]),
    _bits(_point),
  ]);

  /// PKCS 8 with another private value, and the public one as it was.
  String get damagedPem {
    String text(BigInt value) => value.toRadixString(16).padLeft(64, '0');
    final value = _private.d!;
    return changedPem('0420${text(value)}', '0420${text(value ^ BigInt.one)}');
  }

  List<int> _sec1({required bool withCurve}) => _sequence([
    _small(1),
    _octets(_bytesOf(_private.d!, isP224 ? 28 : 32)),
    if (withCurve) _der(0xa0, [_curve]),
    _der(0xa1, [_bits(_point)]),
  ]);

  @override
  List<int> get _pkcs8 => _sequence([
    _small(0),
    _sequence([_ecPublicKey, _curve]),
    _octets(_sec1(withCurve: false)),
  ]);

  @override
  String get oldPem => pemOf('EC PRIVATE KEY', _sec1(withCurve: true));

  List<int> _sign(List<int> body) {
    final signer = ECDSASigner(SHA256Digest(), HMac(SHA256Digest(), 64))
      ..init(true, PrivateKeyParameter<ECPrivateKey>(_private));
    final signature =
        signer.generateSignature(Uint8List.fromList(body)) as ECSignature;
    return _sequence([_integer(signature.r), _integer(signature.s)]);
  }
}

/// An RSA key of [bits] bits.
final class RsaKey extends TestKey {
  /// Makes a key.
  new(this.bits) {
    final generator = RSAKeyGenerator()
      ..init(
        ParametersWithRandom(
          RSAKeyGeneratorParameters(BigInt.from(65537), bits, 64),
          _generatorRandom(),
        ),
      );
    _private = generator.generateKeyPair().privateKey;
  }

  /// Its size.
  final int bits;
  late final RSAPrivateKey _private;

  static final BigInt _e = BigInt.from(65537);

  static final List<int> _algorithm = _sequence([
    const [..._pkcs1, 1],
    _null,
  ]);

  @override
  List<int> get _publicInfo => _sequence([
    _algorithm,
    _bits(_sequence([_integer(_private.n!), _integer(_e)])),
  ]);

  List<int> get _pkcs1Key {
    final d = _private.privateExponent!;
    final p = _private.p!;
    final q = _private.q!;
    return _sequence([
      _small(0),
      _integer(_private.n!),
      _integer(_e),
      _integer(d),
      _integer(p),
      _integer(q),
      _integer(d % (p - BigInt.one)),
      _integer(d % (q - BigInt.one)),
      _integer(q.modInverse(p)),
    ]);
  }

  @override
  List<int> get _pkcs8 =>
      _sequence([_small(0), _algorithm, _octets(_pkcs1Key)]);

  @override
  String get oldPem => pemOf('RSA PRIVATE KEY', _pkcs1Key);
}

/// A certificate with its key.
final class Issued {
  /// Makes a certificate of [name], signed by [issuer], or by itself. A name
  /// that ends in `CA` is of an authority. With a [host] it is of a server:
  /// the four numbers of its address, or its name.
  new(this.name, this.key, {Issued? issuer, Object? host}) {
    const signature = [_ecdsaSha256];
    final now = DateTime.now().toUtc();
    final body = _sequence([
      _der(0xa0, [_small(2)]),
      _integer(BigInt.from(_random.nextInt(1 << 31) + 1)),
      _sequence(signature),
      _nameOf(issuer?.name ?? name),
      _sequence([
        _time(now.subtract(const Duration(hours: 1))),
        _time(now.add(const Duration(hours: 1))),
      ]),
      _nameOf(name),
      key._publicInfo,
      _der(0xa3, [
        _sequence([
          if (name.endsWith('CA'))
            _sequence([
              const [6, 3, 0x55, 0x1d, 19],
              const [1, 1, 255],
              _octets(
                _sequence([
                  const [1, 1, 255],
                ]),
              ),
            ]),
          if (host != null)
            _sequence([
              const [6, 3, 0x55, 0x1d, 17],
              _octets(
                _sequence([
                  if (host is String)
                    _utf8(0x82, host)
                  else
                    _der(0x87, [host as List<int>]),
                ]),
              ),
            ]),
          // An empty list is not allowed: every certificate has this one.
          _sequence([
            const [6, 3, 0x55, 0x1d, 14],
            _octets(_octets(randomBytes(20))),
          ]),
        ]),
      ]),
    ]);
    final signer = (issuer?.key ?? key) as EcKey;
    der = _sequence([body, _sequence(signature), _bits(signer._sign(body))]);
  }

  /// Its common name.
  final String name;

  /// Its key.
  final TestKey key;

  /// Its bytes.
  late final List<int> der;

  /// Its bytes in PEM.
  String get pem => pemOf('CERTIFICATE', der);

  /// The certificate with another bit at [at].
  String damaged(int at) => pemOf('CERTIFICATE', [...der]..[at] = der[at] ^ 1);

  /// The certificate with a version that does not exist.
  String get badVersion {
    final at = latin1.decode(der).indexOf('\xa0\x03\x02\x01\x02');
    return pemOf('CERTIFICATE', [...der]..[at + 4] = 9);
  }

  static List<int> _nameOf(String name) => _sequence([
    _der(0x31, [
      _sequence([
        const [6, 3, 0x55, 4, 3],
        _utf8(0x0c, name),
      ]),
    ]),
  ]);

  static List<int> _time(DateTime at) {
    final digits = at.toIso8601String().replaceAll(RegExp('[^0-9]'), '');
    return _utf8(0x18, '${digits.substring(0, 14)}Z');
  }
}

/// The certificates of a run, with the names of the shared cases.
final class Authority {
  /// The one the fake server trusts.
  final Issued root = Issued('Invented Company Root CA', EcKey());

  /// The one that signs the company.
  late final Issued middle = Issued(
    'Invented Company CA',
    EcKey(),
    issuer: root,
  );

  /// The client certificate.
  late final Issued client = Issued(company, EcKey(), issuer: middle);

  /// Another client.
  late final Issued stranger = Issued(
    'OUTRA EMPRESA INVENTADA',
    EcKey(),
    issuer: middle,
  );

  /// The one that signs the fake server.
  final Issued serverRoot = Issued('Invented Server CA', EcKey());

  /// The fake server.
  late final Issued server = Issued(
    '127.0.0.1',
    EcKey(),
    issuer: serverRoot,
    host: const [127, 0, 0, 1],
  );

  /// A client with a key of 1024 bits.
  late final Issued weak = Issued(company, RsaKey(1024), issuer: middle);

  /// The PEM texts by name.
  late final Map<String, String> pems = {
    'root': root.pem,
    'middle': middle.pem,
    'company': client.pem,
    'stranger': stranger.pem,
    'serverRoot': serverRoot.pem,
    'companyKey': client.key.pem,
    'damagedKey': (client.key as EcKey).damagedPem,
    'badCurveKey': client.key.changedPem(
      '2a8648ce3d030107',
      '2a8648ce3d030109',
    ),
    'strangerKey': stranger.key.pem,
    'companyKeyEncrypted': client.key.encryptedPem('invented'),
    'rsaKey': RsaKey(2048).pem,
    'brokenMiddle': middle.pem.replaceFirstMapped(
      RegExp('(BEGIN CERTIFICATE-----\n).{20}'),
      (m) => '${m[1]}AAAA',
    ),
    'weak': weak.pem,
    'weakKey': weak.key.pem,
    'damaged': client.damaged(4),
    'badVersion': client.badVersion,
  };
}
