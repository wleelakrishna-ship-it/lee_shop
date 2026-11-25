import 'package:intl/intl.dart';

/// Money is stored, transported and compared as integer paise.
abstract final class Money {
  static final NumberFormat _inr = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 2,
  );

  /// Formats paise for display, e.g. `123456` -> `₹1,234.56`.
  static String formatPaise(int paise) => _inr.format(paise / 100);

  /// Parses a rupee string typed by an admin, e.g. `12.50` -> `1250`.
  ///
  /// Returns `null` for malformed input, negative values or more than two
  /// decimal places so callers can show a validation error.
  static int? parseRupeesToPaise(String input) {
    final String cleaned = input.replaceAll(RegExp(r'[₹,\s]'), '').trim();
    if (cleaned.isEmpty) {
      return null;
    }

    final List<String> parts = cleaned.split('.');
    if (parts.length > 2 || parts.first.isEmpty) {
      return null;
    }

    final int? rupees = int.tryParse(parts.first);
    if (rupees == null || rupees < 0) {
      return null;
    }

    final String fraction = parts.length == 2 ? parts[1] : '';
    if (fraction.length > 2) {
      return null;
    }

    final int? paise = int.tryParse(fraction.padRight(2, '0'));
    if (paise == null || paise < 0) {
      return null;
    }

    return rupees * 100 + paise;
  }
}
