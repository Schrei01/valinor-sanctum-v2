import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'discount_store.dart';

/// Local credential format, independent of the UI and database session.
/// PBKDF2 parameters follow the OWASP Password Storage Cheat Sheet:
/// https://cheatsheetseries.owasp.org/cheatsheets/Password_Storage_Cheat_Sheet.html
class PasswordDigest {
  const PasswordDigest({
    required this.saltHex,
    required this.hashHex,
    this.iterations = workFactor,
    this.algorithm = format,
  });

  static const format = 'pbkdf2-hmac-sha256-v1';
  static const workFactor = 600000;
  final String algorithm, saltHex, hashHex;
  final int iterations;

  static void validatePassword(String password) {
    final length = password.runes.length;
    if (length < 12 || length > 256) {
      throw const DiscountException(
        'Usa una contraseña de 12 a 256 caracteres.',
      );
    }
  }

  static Future<PasswordDigest> create(String password) async {
    validatePassword(password);
    final random = Random.secure();
    final salt = List<int>.generate(32, (_) => random.nextInt(256));
    final bytes = await Isolate.run(
      () => derivePasswordBytes(password, salt, workFactor),
    );
    return PasswordDigest(
      saltHex: passwordBytesHex(salt),
      hashHex: passwordBytesHex(bytes),
    );
  }

  Future<bool> matches(String password) async {
    // Bounded work also rejects an unsupported or corrupted credential record.
    if (algorithm != format ||
        iterations < workFactor ||
        iterations > 2000000 ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(saltHex) ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(hashHex)) {
      throw const DiscountException('La configuración de acceso no es válida.');
    }
    if (password.runes.length > 256) return false;
    final salt = _hexBytes(saltHex);
    final rounds = iterations;
    final actual = await Isolate.run(
      () => derivePasswordBytes(password, salt, rounds),
    );
    return constantTimePasswordEquals(actual, _hexBytes(hashHex));
  }
}

/// RFC 8018 PBKDF2 with HMAC-SHA-256. Public for known-answer vector tests;
/// credentials always use [PasswordDigest.workFactor] and 32 output bytes.
List<int> derivePasswordBytes(
  String password,
  List<int> salt,
  int iterations, {
  int length = 32,
}) {
  if (iterations < 1 || iterations > 2000000 || length < 1 || length > 1024) {
    throw ArgumentError('Invalid PBKDF2 parameters');
  }
  final prf = Hmac(sha256, utf8.encode(password));
  final output = BytesBuilder(copy: false);
  for (var block = 1; output.length < length; block++) {
    final suffix = [
      block >> 24 & 255,
      block >> 16 & 255,
      block >> 8 & 255,
      block & 255,
    ];
    var u = prf.convert([...salt, ...suffix]).bytes;
    final combined = Uint8List.fromList(u);
    for (var round = 1; round < iterations; round++) {
      u = prf.convert(u).bytes;
      for (var i = 0; i < combined.length; i++) {
        combined[i] ^= u[i];
      }
    }
    output.add(combined);
  }
  return output.takeBytes().sublist(0, length);
}

/// No early return depends on the first differing byte. Stored digests are
/// validated as exactly 32 bytes before this comparison.
bool constantTimePasswordEquals(List<int> a, List<int> b) {
  var difference = a.length ^ b.length;
  final length = max(a.length, b.length);
  for (var i = 0; i < length; i++) {
    difference |= (i < a.length ? a[i] : 0) ^ (i < b.length ? b[i] : 0);
  }
  return difference == 0;
}

String passwordBytesHex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
List<int> _hexBytes(String value) => [
  for (var i = 0; i < value.length; i += 2)
    int.parse(value.substring(i, i + 2), radix: 16),
];
