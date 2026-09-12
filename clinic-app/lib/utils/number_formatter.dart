import 'package:intl/intl.dart';

/// Formats a number with thousand separators for better readability
/// Numbers >= 10,000 will be formatted with commas (e.g., 600,000)
/// Numbers < 10,000 will be displayed without separators (e.g., 5000)
String formatCurrency(double value, {bool forceFormat = true}) {
  final formatter = NumberFormat('#,###.##', 'en_US');
  return formatter.format(value);
}

/// Formats a number with thousand separators and currency suffix
/// Example: formatCurrencyWithSuffix(600000) => "600,000 IQD"
String formatCurrencyWithSuffix(double value, {String suffix = 'IQD', bool forceFormat = false}) {
  return '${formatCurrency(value, forceFormat: forceFormat)} $suffix';
}
