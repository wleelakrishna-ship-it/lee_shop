import 'package:flutter_test/flutter_test.dart';
import 'package:lee_shop/core/validation/validators.dart';

void main() {
  group('Validators.email', () {
    test('accepts valid addresses', () {
      expect(Validators.email('customer@example.com'), isNull);
      expect(Validators.email('admin+shop@lee.co.in'), isNull);
    });

    test('rejects invalid or empty addresses', () {
      expect(Validators.email(''), isNotNull);
      expect(Validators.email('not-an-email'), isNotNull);
      expect(Validators.email('a@b'), isNotNull);
    });
  });

  group('Validators.password', () {
    test('requires 8+ characters with a letter and a number', () {
      expect(Validators.password('shop1234'), isNull);
      expect(Validators.password('short1'), isNotNull);
      expect(Validators.password('12345678'), isNotNull);
      expect(Validators.password('password'), isNotNull);
      expect(Validators.password(null), isNotNull);
    });
  });

  group('Validators.phone', () {
    test('accepts Indian mobile numbers with separators', () {
      expect(Validators.phone('9876543210'), isNull);
      expect(Validators.phone('+91 98765 43210'), isNull);
    });

    test('rejects invalid numbers', () {
      expect(Validators.phone('1234567890'), isNotNull);
      expect(Validators.phone('98765'), isNotNull);
      expect(Validators.phone(''), isNotNull);
    });
  });

  test('Validators.required trims whitespace', () {
    expect(Validators.required('   '), isNotNull);
    expect(Validators.required('ok'), isNull);
  });
}
