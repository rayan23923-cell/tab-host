import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

class CurrencyInputFormatter extends TextInputFormatter {
  final NumberFormat _formatter = NumberFormat('#,###.##', 'en_US');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.isEmpty) {
      return newValue.copyWith(text: '');
    }

    // Handle decimal point input
    if (newValue.text.endsWith('.') && !oldValue.text.contains('.')) {
      return newValue;
    }

    // Strip non-numeric characters (except decimal point)
    String stripped = newValue.text.replaceAll(RegExp(r'[^\d.]'), '');
    
    // Ensure only one decimal point
    List<String> parts = stripped.split('.');
    if (parts.length > 2) {
      stripped = '${parts[0]}.${parts.sublist(1).join('')}';
    }

    double? value = double.tryParse(stripped);
    if (value == null) {
      return oldValue;
    }

    // Format the integer part
    String formatted = _formatter.format(value);
    
    // Maintain trailing decimal point or zeros if they were being typed
    if (stripped.contains('.')) {
      String decimalPart = stripped.split('.')[1];
      formatted = '${_formatter.format(value.floor())}.$decimalPart';
    }

    return newValue.copyWith(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }

  static double parse(String text) {
    return double.tryParse(text.replaceAll(',', '')) ?? 0;
  }
}
