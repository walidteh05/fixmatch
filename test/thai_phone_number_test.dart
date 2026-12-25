import 'package:flutter_test/flutter_test.dart';
import 'package:fixmatch/features/phone/domain/thai_phone_number.dart';

void main() {
  group('Thai phone number validation', () {
    test('accepts Thai mobile numbers in local and +66 formats', () {
      expect(isValidThaiPhoneNumber('0812345678'), isTrue);
      expect(isValidThaiPhoneNumber('+66812345678'), isTrue);
      expect(isValidThaiPhoneNumber('081-234-5678'), isTrue);
      expect(isValidThaiPhoneNumber('+66 81 234 5678'), isTrue);
    });

    test('accepts supported landline numbers in local and +66 formats', () {
      expect(isValidThaiPhoneNumber('021234567'), isTrue);
      expect(isValidThaiPhoneNumber('+6621234567'), isTrue);
      expect(isValidThaiPhoneNumber('038123456'), isTrue);
      expect(isValidThaiPhoneNumber('+66 38 123 456'), isTrue);
    });

    test('rejects mobile numbers with 9 or 11 digits', () {
      expect(isValidThaiPhoneNumber('081234567'), isFalse);
      expect(isValidThaiPhoneNumber('08123456789'), isFalse);
    });

    test('rejects letters, dialer commands, and unsupported formats', () {
      for (final phone in [
        '08123abc78',
        '0812345678,123',
        '0812345678;123',
        '*21*0812345678#',
        '++66812345678',
        '+660812345678',
      ]) {
        expect(isValidThaiPhoneNumber(phone), isFalse, reason: phone);
      }
    });

    test(
      'normalizes allowed spaces and hyphens without accepting other chars',
      () {
        expect(normalizeThaiPhoneNumber(' 081 - 234 - 5678 '), '0812345678');
        expect(normalizeThaiPhoneNumber('+66 81-234-5678'), '+66812345678');
      },
    );
  });
}
