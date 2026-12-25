import 'package:flutter/services.dart';

// Input checks shared by the app's forms. The backend checks the same values
// again; these give the user a quick message before anything is sent.
class Validators {
  Validators._();

  static final RegExp _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  static String digitsOnly(String value) => value.replaceAll(RegExp(r'\D'), '');

  static bool isEmail(String value) => _email.hasMatch(value.trim());

  // A Pakistani mobile number: 0300-1234567, 03001234567 or +92 300 1234567.
  static bool isMobile(String value) {
    final digits = digitsOnly(value);
    return (digits.length == 11 && digits.startsWith('03')) ||
        (digits.length == 12 && digits.startsWith('923'));
  }

  // For a mobile number box: digits only, 11 at most. A pasted or autofilled
  // +92 300 1234567 becomes 03001234567 instead of being cut short.
  static final List<TextInputFormatter> mobileInput = [
    FilteringTextInputFormatter.digitsOnly,
    TextInputFormatter.withFunction((oldValue, newValue) {
      final digits = newValue.text;
      if (digits.length != 12 || !digits.startsWith('923')) return newValue;
      return TextEditingValue(
        text: '0${digits.substring(2)}',
        selection: const TextSelection.collapsed(offset: 11),
      );
    }),
    LengthLimitingTextInputFormatter(11),
  ];

  static const passwordRule =
      'Use at least 8 characters with an uppercase letter, a lowercase letter, a number and a special character (e.g. @ # !).';

  // What is missing from a new password, or null. Sign-in does not use this,
  // so accounts with an older password still work.
  static String? passwordProblem(String value) {
    if (value.length < 8) return 'Password must be at least 8 characters';
    if (!value.contains(RegExp(r'[A-Z]'))) return 'Password must have an uppercase letter';
    if (!value.contains(RegExp(r'[a-z]'))) return 'Password must have a lowercase letter';
    if (!value.contains(RegExp(r'[0-9]'))) return 'Password must have a number';
    if (!value.contains(RegExp(r'[^A-Za-z0-9\s]'))) return 'Password must have a special character, e.g. @ # !';
    return null;
  }

  // A card expiry as MM/YY with a month of 01 to 12.
  static bool isExpiryFormat(String value) {
    final match = RegExp(r'^(\d{2})/(\d{2})$').firstMatch(value.trim());
    if (match == null) return false;
    final month = int.parse(match.group(1)!);
    return month >= 1 && month <= 12;
  }

  // true when the MM/YY month is already over. A card works to the end of
  // its expiry month.
  static bool isCardExpired(String value, {DateTime? now}) {
    if (!isExpiryFormat(value)) return false;
    final parts = value.trim().split('/');
    final last = (2000 + int.parse(parts[1])) * 12 + int.parse(parts[0]);
    final today = now ?? DateTime.now();
    return last < today.year * 12 + today.month;
  }

  // What is wrong with a card expiry, or null.
  static String? expiryProblem(String value) {
    if (!isExpiryFormat(value)) return 'Enter the expiry as MM/YY, e.g. 08/29';
    if (isCardExpired(value)) return 'This card has expired';
    return null;
  }

  // A CNIC number: 13 digits, with or without dashes (35202-1234567-1).
  static bool isCnic(String value) => digitsOnly(value).length == 13;

  // A Pakistani IBAN: PK, two check digits, a 4-letter bank code and 16 digits.
  static bool isIban(String value) =>
      RegExp(r'^PK\d{2}[A-Z]{4}\d{16}$').hasMatch(value.replaceAll(' ', '').toUpperCase());

  // What to fix in a payout account form, or null when it is complete.
  static String? payoutAccountProblem({
    required bool isBank,
    required String number,
    required String holderName,
    String bankName = '',
    String iban = '',
  }) {
    if (isBank) {
      if (bankName.trim().isEmpty) return 'Enter the bank name';
      if (digitsOnly(number).length < 8) return 'Enter the full account number';
      if (iban.trim().isNotEmpty && !isIban(iban)) {
        return 'Enter a valid IBAN, e.g. PK36HABB0000123456789012';
      }
    } else if (!isMobile(number)) {
      return 'Enter the wallet mobile number, e.g. 0300-1234567';
    }
    if (holderName.trim().isEmpty) return 'Enter the account holder name';
    return null;
  }

  // A number greater than zero, or null when the text is not one.
  static double? positiveNumber(String value) {
    final number = double.tryParse(value.trim());
    if (number == null || number <= 0) return null;
    return number;
  }
}
