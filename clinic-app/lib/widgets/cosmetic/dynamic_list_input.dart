import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class DynamicListInput<T> extends StatefulWidget {
  final List<T> initialValues;
  final String label;
  final bool isNumber;
  final Function(List<T>) onChanged;

  const DynamicListInput({
    super.key,
    required this.initialValues,
    required this.label,
    this.isNumber = false,
    required this.onChanged,
  });

  @override
  State<DynamicListInput<T>> createState() => _DynamicListInputState<T>();
}

class _DynamicListInputState<T> extends State<DynamicListInput<T>> {
  late List<TextEditingController> _controllers;

  @override
  void initState() {
    super.initState();
    _controllers = widget.initialValues.isEmpty 
        ? [TextEditingController()]
        : widget.initialValues.map((v) => TextEditingController(text: v.toString())).toList();
  }

  @override
  void dispose() {
    for (var c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  void _update() {
    final values = _controllers
        .map((c) => c.text.trim())
        .where((text) => text.isNotEmpty)
        .map((text) {
          if (widget.isNumber) {
            return (double.tryParse(text) ?? 0.0) as T;
          }
          return text as T;
        })
        .toList();
    widget.onChanged(values);
  }

  void _add() {
    setState(() {
      _controllers.add(TextEditingController());
    });
    _update();
  }

  void _remove(int index) {
    setState(() {
      _controllers[index].dispose();
      _controllers.removeAt(index);
    });
    _update();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(widget.label, style: const TextStyle(fontWeight: FontWeight.bold)),
            IconButton(
              icon: const Icon(Icons.add_circle, color: Colors.green),
              onPressed: _add,
            ),
          ],
        ),
        ..._controllers.asMap().entries.map((entry) {
          int idx = entry.key;
          var controller = entry.value;
          return Padding(
            padding: const EdgeInsets.only(bottom: 8.0),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: controller,
                    decoration: InputDecoration(
                      hintText: widget.isNumber ? '0.0' : 'Value',
                      border: const OutlineInputBorder(),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    ),
                    keyboardType: widget.isNumber ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
                    inputFormatters: widget.isNumber ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))] : [],
                    onChanged: (_) => _update(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  icon: const Icon(Icons.remove_circle_outline, color: Colors.red),
                  onPressed: () => _remove(idx),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }
}
