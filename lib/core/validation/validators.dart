/// Reusable form validators shared by customer and admin forms.
abstract final class Validators {
  static final RegExp _emailPattern = RegExp(r'^[\w.+-]+@[\w-]+\.[\w.-]+$');
  static final RegExp _phonePattern = RegExp(r'^[6-9]\d{9}$');

  static String? required(String? value, {String message = 'Required'}) {
    if (value == null || value.trim().isEmpty) {
      return message;
    }
    return null;
  }

  static String? email(String? value) {
    final String? missing = required(value, message: 'Enter your email');
    if (missing != null) {
      return missing;
    }
    if (!_emailPattern.hasMatch(value!.trim())) {
      return 'Enter a valid email address';
    }
    return null;
  }

  /// Requires at least 8 characters with a letter and a number.
  static String? password(String? value) {
    final String? missing = required(value, message: 'Enter your password');
    if (missing != null) {
      return missing;
    }
    if (value!.length < 8) {
      return 'Use at least 8 characters';
    }
    if (!RegExp(r'[A-Za-z]').hasMatch(value) ||
        !RegExp(r'\d').hasMatch(value)) {
      return 'Include at least one letter and one number';
    }
    return null;
  }

  /// Indian mobile number: 10 digits starting with 6-9.
  static String? phone(String? value) {
    final String? missing = required(value, message: 'Enter your phone number');
    if (missing != null) {
      return missing;
    }
    String digits = value!.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 12 && digits.startsWith('91')) {
      digits = digits.substring(2);
    } else if (digits.length == 11 && digits.startsWith('0')) {
      digits = digits.substring(1);
    }
    if (!_phonePattern.hasMatch(digits)) {
      return 'Enter a valid 10-digit mobile number';
    }
    return null;
  }
}
