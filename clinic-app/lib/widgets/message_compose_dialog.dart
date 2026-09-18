import 'package:flutter/material.dart';
import '../services/messaging_service.dart';

/// Lets staff edit a pre-filled message and send it to [phoneNumber] via the device's native SMS
/// app or WhatsApp — both launched through `url_launcher` (see `MessagingService`), so this only
/// opens the composer with the text already in it; the user still taps send in that native app.
/// No SMS gateway/API involved, so this works the same with or without a data connection, exactly
/// like every other "hand off to the OS" action already in this app (e.g. `tel:`/`mailto:` links).
Future<void> showMessageComposeDialog(
  BuildContext context, {
  required String phoneNumber,
  String initialMessage = '',
  String? title,
}) {
  final messagingService = MessagingService();
  final controller = TextEditingController(text: initialMessage);

  return showDialog(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title ?? 'Message to $phoneNumber'),
      content: TextField(
        controller: controller,
        maxLines: 4,
        decoration: const InputDecoration(
          hintText: 'Enter message...',
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
        IconButton(
          onPressed: () async {
            final success = await messagingService.sendWhatsApp(phoneNumber: phoneNumber, message: controller.text);
            if (success && dialogContext.mounted) Navigator.pop(dialogContext);
          },
          icon: const Icon(Icons.chat_bubble_outline, color: Colors.green),
          tooltip: 'WhatsApp',
        ),
        ElevatedButton(
          onPressed: () async {
            final success = await messagingService.sendSMS(phoneNumber: phoneNumber, message: controller.text);
            if (success && dialogContext.mounted) Navigator.pop(dialogContext);
          },
          style: ElevatedButton.styleFrom(backgroundColor: Colors.blue),
          child: const Text('Send SMS', style: TextStyle(color: Colors.white)),
        ),
      ],
    ),
  );
}
