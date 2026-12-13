import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:valinor_sanctum_2/features/discounts/domain/discount_store.dart';
import 'package:valinor_sanctum_2/features/discounts/domain/password_digest.dart';

void main() {
  test('PBKDF2 HMAC SHA256 matches both RFC 7914 section 11 vectors', () {
    // https://www.rfc-editor.org/rfc/rfc7914#section-11
    expect(
      passwordBytesHex(
        derivePasswordBytes('passwd', utf8.encode('salt'), 1, length: 64),
      ),
      '55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc'
      '49ca9cccf179b645991664b39d77ef317c71b845b1e30bd509112041d3a19783',
    );
    expect(
      passwordBytesHex(
        derivePasswordBytes('Password', utf8.encode('NaCl'), 80000, length: 64),
      ),
      '4ddcd8f60b98be21830cee5ef22701f9641a4418d04c0414aeff08876b34ab56'
      'a1d425a1225833549adb841b51c9b3176a272bdebba1d078478f62b397f33c8d',
    );
  });

  test('digest comparison checks first and last byte and length', () {
    expect(constantTimePasswordEquals([1, 2, 3], [1, 2, 3]), isTrue);
    expect(constantTimePasswordEquals([0, 2, 3], [1, 2, 3]), isFalse);
    expect(constantTimePasswordEquals([1, 2, 0], [1, 2, 3]), isFalse);
    expect(constantTimePasswordEquals([1, 2, 3], [1, 2, 3, 0]), isFalse);
  });

  test(
    'password policy permits unicode and spaces and bounds input length',
    () {
      expect(
        () => PasswordDigest.validatePassword('Una frase élfica larga'),
        returnsNormally,
      );
      expect(
        () => PasswordDigest.validatePassword('corta'),
        throwsA(isA<DiscountException>()),
      );
      expect(
        () => PasswordDigest.validatePassword('x' * 257),
        throwsA(isA<DiscountException>()),
      );
    },
  );

  test('invalid stored algorithms and unbounded work are rejected', () async {
    for (final digest in [
      PasswordDigest(algorithm: 'sha256', saltHex: 'a' * 64, hashHex: 'b' * 64),
      PasswordDigest(iterations: 1, saltHex: 'a' * 64, hashHex: 'b' * 64),
      PasswordDigest(iterations: 2000001, saltHex: 'a' * 64, hashHex: 'b' * 64),
      PasswordDigest(saltHex: 'a' * 63, hashHex: 'b' * 64),
    ]) {
      await expectLater(
        digest.matches('Una contraseña larga'),
        throwsA(isA<DiscountException>()),
      );
    }
  });
}
