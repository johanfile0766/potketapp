/// Integer-only money utilities storing amounts in satang (1 THB = 100 satang).
/// Never use floating-point doubles for monetary arithmetic or aggregation.
class MoneyUtils {
  MoneyUtils._();

  /// Parses a decimal currency string (e.g. "1,250.50", "120.5", "500") into satang.
  /// Returns null if the string is empty, malformed, has more than 2 decimal places,
  /// or represents a negative value when [allowNegative] is false.
  static int? parseToSatang(
    String raw, {
    bool allowNegative = false,
    bool allowZero = true,
  }) {
    final cleaned = raw.trim().replaceAll(',', '').replaceAll('฿', '').replaceAll(' ', '');
    if (cleaned.isEmpty) return null;

    final match = RegExp(r'^([+-]?)(\d+)(?:\.(\d{0,2}))?$').firstMatch(cleaned);
    if (match == null) return null;

    final signStr = match.group(1) ?? '';
    final intPartStr = match.group(2)!;
    final fracPartStr = match.group(3) ?? '';

    final isNegative = signStr == '-';
    if (isNegative && !allowNegative) return null;

    final intPart = int.tryParse(intPartStr);
    if (intPart == null) return null;

    final paddedFrac = fracPartStr.padRight(2, '0');
    final fracPart = int.tryParse(paddedFrac);
    if (fracPart == null) return null;

    final absSatang = (intPart * 100) + fracPart;
    final result = isNegative ? -absSatang : absSatang;
    if (!allowZero && result == 0) return null;
    return result;
  }

  /// Formats integer satang into localized currency string without double rounding.
  static String formatSatang(
    int satang, {
    String symbol = '฿',
    bool showSign = false,
    bool trimZeroDecimals = false,
  }) {
    final isNegative = satang < 0;
    final absVal = satang.abs();
    final baht = absVal ~/ 100;
    final st = absVal % 100;

    final bahtFormatted = _formatWithCommas(baht);
    final sign = isNegative
        ? '-'
        : (showSign && satang > 0 ? '+' : '');

    if (trimZeroDecimals && st == 0) {
      return '$sign$symbol$bahtFormatted';
    }
    final stFormatted = st.toString().padLeft(2, '0');
    return '$sign$symbol$bahtFormatted.$stFormatted';
  }

  /// Formats integer satang as plain decimal string (e.g. "1234.56") for CSV/JSON/inputs.
  static String toPlainDecimal(int satang) {
    final isNegative = satang < 0;
    final absVal = satang.abs();
    final baht = absVal ~/ 100;
    final st = absVal % 100;
    return '${isNegative ? '-' : ''}$baht.${st.toString().padLeft(2, '0')}';
  }

  /// Splits [totalSatang] into [count] equal integer installments.
  /// Any remainder satang is placed strictly on the final installment so the
  /// sum across all installments equals [totalSatang] exactly.
  static List<int> splitInstallments(int totalSatang, int count) {
    if (count <= 0) {
      throw ArgumentError.value(count, 'count', 'Must be at least 1');
    }
    if (totalSatang < 0) {
      throw ArgumentError.value(totalSatang, 'totalSatang', 'Must be non-negative');
    }
    final base = totalSatang ~/ count;
    final remainder = totalSatang % count;
    return List<int>.generate(
      count,
      (index) => index == count - 1 ? base + remainder : base,
      growable: false,
    );
  }

  /// Computes a display-only percentage using double strictly for UI rendering.
  static double percentageForUi(int partSatang, int totalSatang) {
    if (totalSatang == 0) return 0.0;
    return (partSatang * 100.0) / totalSatang;
  }

  static String _formatWithCommas(int number) {
    final str = number.toString();
    final buffer = StringBuffer();
    for (var i = 0; i < str.length; i++) {
      final remaining = str.length - i;
      if (i > 0 && remaining % 3 == 0) {
        buffer.write(',');
      }
      buffer.write(str[i]);
    }
    return buffer.toString();
  }
}
