import 'package:flutter/material.dart';
import '../services/messaging_service.dart';
import '../services/clinic_system_api_service.dart';

/// Lets staff edit a pre-filled message and send it to [phoneNumber]. WhatsApp always opens the
/// device's native app via `url_launcher` (see `MessagingService`) — there's no server-side
/// WhatsApp capability to route through. SMS prefers the clinic-host server's own SIM when
/// [clinicId] is given and the server reports it has one (see `ClinicSystemApiService.sendServerSms`);
/// that fires-and-forgets from the clinic station itself, so it works regardless of which staff
/// device is running this app. If [clinicId] is omitted, the server has no SIM, or the request
/// fails for any reason (offline, older server without this route), the doctor is shown exactly
/// why before anything happens, and only continues to the device-local native SMS composer (the
/// same one used before this feature existed) if they explicitly confirm — the send is never
/// silently redirected to their own device without them knowing.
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

  /// Returns (sent: true) on a confirmed server send, or (sent: false, reason: ...) with `reason`
  /// null when the server has no SMS service at all (no SIM, offline, older server without this
  /// route) and non-null when the server does have one but this particular send failed.
  Future<({bool sent, String? reason})> trySendViaServer(String message) async {
    if (clinicId == null) return (sent: false, reason: null);
    try {
      final result = await apiService.sendServerSms(clinicId: clinicId, phoneNumber: phoneNumber, message: message);
      if (result['status'] == 'sent') return (sent: true, reason: null);
      if (result['status'] == 'failed') {
        return (sent: false, reason: result['reason'] as String? ?? 'unknown error');
      }
      return (sent: false, reason: null);
    } catch (_) {
      return (sent: false, reason: null);
    }
  }

  return showDialog(
    context: context,
    builder: (dialogContext) => AlertDialog(scrollable: true, 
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
            final serverResult = await trySendViaServer(message);
            if (serverResult.sent) {
              messenger.showSnackBar(const SnackBar(content: Text('SMS sent')));
              if (dialogContext.mounted) Navigator.pop(dialogContext);
              return;
            }

            if (!dialogContext.mounted) return;
            final proceedWithDeviceSms = await showDialog<bool>(
              context: dialogContext,
              builder: (alertContext) => AlertDialog(
                title: const Text('No server SMS service'),
                content: Text(
                  serverResult.reason != null
                      ? 'The clinic server tried to send this SMS but it failed (${serverResult.reason}). '
                          'Send it from this device instead?'
                      : 'This clinic-host server has no SMS service available (no SIM/telephony, or it is '
                          'offline). Send it from this device instead?',
                ),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(alertContext, false), child: const Text('Cancel')),
                  ElevatedButton(onPressed: () => Navigator.pop(alertContext, true), child: const Text('Send from my device')),
                ],
              ),
            );
            if (proceedWithDeviceSms != true || !dialogContext.mounted) return;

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
