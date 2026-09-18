import 'package:flutter/material.dart';
import '../services/messaging_service.dart';
import '../services/clinic_system_api_service.dart';

/// Lets staff edit a pre-filled message and send it to [phoneNumber]. WhatsApp always opens the
/// device's native app via `url_launcher` (see `MessagingService`) — there's no server-side
/// WhatsApp capability to route through. SMS prefers the clinic-host server's own SIM when
/// [clinicId] is given and the server reports it has one (see `ClinicSystemApiService.sendServerSms`);
/// that fires-and-forgets from the clinic station itself, so it works regardless of which staff
/// device is running this app. If [clinicId] is omitted, the server has no SIM, or the request
/// fails for any reason (offline, older server without this route), this falls back to the same
/// device-local native SMS composer as before — the user still taps send in that native app.
Future<void> showMessageComposeDialog(
  BuildContext context, {
  required String phoneNumber,
  String initialMessage = '',
  String? title,
  String? clinicId,
}) {
  final messagingService = MessagingService();
  final apiService = ClinicSystemApiService();
  final controller = TextEditingController(text: initialMessage);
  final messenger = ScaffoldMessenger.of(context);

  Future<bool> trySendViaServer(String message) async {
    if (clinicId == null) return false;
    try {
      final result = await apiService.sendServerSms(clinicId: clinicId, phoneNumber: phoneNumber, message: message);
      if (result['status'] == 'sent') return true;
      if (result['status'] == 'failed') {
        messenger.showSnackBar(SnackBar(content: Text('Server SMS failed: ${result['reason'] ?? 'unknown error'}')));
      }
      return false;
    } catch (_) {
      return false;
    }
  }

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
            final message = controller.text;
            if (await trySendViaServer(message)) {
              messenger.showSnackBar(const SnackBar(content: Text('SMS sent')));
              if (dialogContext.mounted) Navigator.pop(dialogContext);
              return;
            }
            final success = await messagingService.sendSMS(phoneNumber: phoneNumber, message: message);
            if (success && dialogContext.mounted) Navigator.pop(dialogContext);
          },
          style: ElevatedButton.styleFrom(backgroundColor: Colors.blue),
          child: const Text('Send SMS', style: TextStyle(color: Colors.white)),
        ),
      ],
    ),
  );
}
