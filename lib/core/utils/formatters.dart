import 'package:all_commerce/core/constants/product_units.dart';
import 'package:intl/intl.dart';

abstract final class Formatters {
  /// '$1.234' for whole amounts, '$1.234,56' with cents (es_AR style).
  static String price(num value) {
    final bool hasCents = value % 1 != 0;
    final int digits = hasCents ? 2 : 0;
    final NumberFormat format = NumberFormat.decimalPattern('es_AR')
      ..minimumFractionDigits = digits
      ..maximumFractionDigits = digits;
    return '\$${format.format(value)}';
  }

  /// '2' / '1,25' — quantity, trims trailing zeros (es_AR decimals).
  static String qty(num value) {
    final NumberFormat format = NumberFormat.decimalPattern('es_AR')
      ..maximumFractionDigits = 3;
    return format.format(value);
  }

  /// '2 un.' / '1,25 kg' — quantity with its unit label.
  static String qtyLabel(num value, String unit) =>
      '${qty(value)} ${ProductUnit.labelOf(unit)}';

  /// 'dd/MM HH:mm' — short timestamp for order lists (local timezone).
  static String dateTime(DateTime value) {
    return DateFormat('dd/MM HH:mm').format(value.toLocal());
  }

  /// 'dd/MM/yyyy' — plain date with year (local timezone).
  static String date(DateTime value) {
    return DateFormat('dd/MM/yyyy').format(value.toLocal());
  }

  /// Formats raw E.164 / local digits into a readable phone string
  /// (e.g. '5491123910054' -> '+54 9 11 2391-0054').
  static String phone(String raw) {
    final String trimmed = raw.trim();
    final String digits = trimmed.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return trimmed;
    if (digits.length == 13 && digits.startsWith('54911')) {
      return '+54 9 11 ${digits.substring(5, 9)}-${digits.substring(9)}';
    }
    if (digits.length == 13 && digits.startsWith('549')) {
      final String local = digits.substring(3);
      return '+54 9 ${local.substring(0, 3)} '
          '${local.substring(3, 6)}-${local.substring(6)}';
    }
    if (digits.length == 12 && digits.startsWith('5411')) {
      return '+54 11 ${digits.substring(4, 8)}-${digits.substring(8)}';
    }
    if (digits.length == 10 && digits.startsWith('11')) {
      return '11 ${digits.substring(2, 6)}-${digits.substring(6)}';
    }
    if (digits.length == 10) {
      return '${digits.substring(0, 3)} '
          '${digits.substring(3, 6)}-${digits.substring(6)}';
    }
    if (digits.length >= 11 && !trimmed.startsWith('+')) {
      return '+$digits';
    }
    return trimmed;
  }
}
