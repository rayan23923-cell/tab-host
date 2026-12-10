import 'package:flutter/material.dart';

import 'ph_strings.dart';

/// A whole-number field with − and + buttons beside it, for counts such as units per pack,
/// packs received or a reorder level.
///
/// The buttons let the count be chosen without the keyboard at all: on the web version on
/// iPhone the number field could keep its first value (always 1) because the keypad's typing
/// didn't reach it. Tapping the field also selects its number, so typing replaces it instead
/// of being added beside it.
class PhCountField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final int min;
  final InputDecoration? decoration;
  final ValueChanged<String>? onChanged;
  final FormFieldValidator<String>? validator;

  const PhCountField({
    super.key,
    required this.controller,
    required this.label,
    this.min = 0,
    this.decoration,
    this.onChanged,
    this.validator,
  });

  void _step(int by) {
    final now = phParseInt(controller.text) ?? (by > 0 ? min - 1 : min);
    final next = (now + by) < min ? min : now + by;
    final text = '$next';
    controller.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
    onChanged?.call(text);
  }

  void _selectAll() {
    // After the tap: the browser places its caret on tap, which would undo a selection made now.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (controller.text.isEmpty) return;
      controller.selection = TextSelection(baseOffset: 0, extentOffset: controller.text.length);
    });
  }

  @override
  Widget build(BuildContext context) {
    final base = decoration ?? const InputDecoration();
    return TextFormField(
      controller: controller,
      keyboardType: TextInputType.number,
      inputFormatters: const [PhNumberFormatter(decimal: false)],
      textAlign: TextAlign.center,
      decoration: base.copyWith(
        labelText: label,
        isDense: true,
        prefixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 36),
        suffixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 36),
        prefixIcon: IconButton(
          tooltip: '−',
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          iconSize: 22,
          icon: const Icon(Icons.remove_circle_outline),
          onPressed: () => _step(-1),
        ),
        suffixIcon: IconButton(
          tooltip: '+',
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          iconSize: 22,
          icon: const Icon(Icons.add_circle_outline),
          onPressed: () => _step(1),
        ),
      ),
      validator: validator,
      onTap: _selectAll,
      onChanged: onChanged,
    );
  }
}
