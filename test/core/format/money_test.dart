import 'package:flutter_test/flutter_test.dart';
import 'package:lee_shop/core/format/money.dart';

void main() {
  group('Money.formatPaise', () {
    test('formats zero and paise-only amounts', () {
      expect(Money.formatPaise(0), '₹0.00');
      expect(Money.formatPaise(5), '₹0.05');
    });

    test('uses Indian digit grouping', () {
      expect(Money.formatPaise(123456), '₹1,234.56');
      expect(Money.formatPaise(12345678), '₹1,23,456.78');
      expect(Money.formatPaise(100000000), '₹10,00,000.00');
    });
  });

  group('Money.parseRupeesToPaise', () {
    test('parses plain and decorated rupee input', () {
      expect(Money.parseRupeesToPaise('12.50'), 1250);
      expect(Money.parseRupeesToPaise('₹1,234.56'), 123456);
      expect(Money.parseRupeesToPaise('12.5'), 1250);
      expect(Money.parseRupeesToPaise('0'), 0);
    });

    test('rejects malformed or negative input', () {
      expect(Money.parseRupeesToPaise(''), isNull);
      expect(Money.parseRupeesToPaise('abc'), isNull);
      expect(Money.parseRupeesToPaise('-5'), isNull);
      expect(Money.parseRupeesToPaise('12.345'), isNull);
      expect(Money.parseRupeesToPaise('.50'), isNull);
    });
  });
}
