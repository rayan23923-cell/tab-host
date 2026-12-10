import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/l10n_provider.dart';

/// Full-screen editor for long text such as medical notes and prescription instructions.
///
/// On a phone, and above all in the browser version, the on-screen keyboard can cover a notes
/// field that sits low on a busy screen. Here the text box fills whatever space is left above the
/// keyboard and the Save button sits in the app bar at the top, so nothing the doctor needs is
/// ever hidden behind the keyboard.
///
/// Returns the edited text, or null if the doctor backed out without saving.
Future<String?> openFullScreenTextEditor(
  BuildContext context, {
  required String title,
  required String initialText,
  TextDirection? textDirection,
}) {
  return Navigator.of(context).push<String>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _FullScreenTextEditor(title: title, initialText: initialText, textDirection: textDirection),
    ),
  );
}

/// Small "expand" button to put in a notes field's suffix (or next to it) that opens
/// [openFullScreenTextEditor] and writes the result back into [controller].
class ExpandEditorButton extends StatelessWidget {
  const ExpandEditorButton({
    super.key,
    required this.controller,
    required this.title,
    this.onSaved,
    this.enabled = true,
  });

  final TextEditingController controller;
  final String title;
  final ValueChanged<String>? onSaved;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.open_in_full, size: 20),
      tooltip: context.read<L10nProvider>().translate('expand_editor'),
      onPressed: !enabled
          ? null
          : () async {
              final dir = Directionality.maybeOf(context);
              final result = await openFullScreenTextEditor(
                context,
                title: title,
                initialText: controller.text,
                textDirection: dir,
              );
              if (result == null) return;
              controller.value = TextEditingValue(
                text: result,
                selection: TextSelection.collapsed(offset: result.length),
              );
              onSaved?.call(result);
            },
    );
  }
}

class _FullScreenTextEditor extends StatefulWidget {
  const _FullScreenTextEditor({required this.title, required this.initialText, this.textDirection});

  final String title;
  final String initialText;
  final TextDirection? textDirection;

  @override
  State<_FullScreenTextEditor> createState() => _FullScreenTextEditorState();
}

class _FullScreenTextEditorState extends State<_FullScreenTextEditor> {
  late final TextEditingController _controller = TextEditingController(text: widget.initialText)
    ..selection = TextSelection.collapsed(offset: widget.initialText.length);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final field = TextField(
      controller: _controller,
      autofocus: true,
      expands: true,
      maxLines: null,
      minLines: null,
      keyboardType: TextInputType.multiline,
      textAlignVertical: TextAlignVertical.top,
      decoration: const InputDecoration(border: OutlineInputBorder(), alignLabelWithHint: true),
    );
    return Scaffold(
      // The default, but spelled out: the body shrinks to the space above the keyboard.
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        title: Text(widget.title, overflow: TextOverflow.ellipsis),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.of(context).pop(_controller.text),
            icon: const Icon(Icons.check),
            label: Text(l10n.translate('save')),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: widget.textDirection == null
              ? field
              : Directionality(textDirection: widget.textDirection!, child: field),
        ),
      ),
    );
  }
}
