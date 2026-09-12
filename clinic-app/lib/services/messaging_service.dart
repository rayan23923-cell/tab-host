import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/foundation.dart';

class MessagingService {
  Future<bool> sendSMS({
    required String phoneNumber,
    required String message,
  }) async {
    final Uri smsUri = Uri.parse('sms:$phoneNumber?body=${Uri.encodeComponent(message)}');
    
    try {
      if (await canLaunchUrl(smsUri)) {
        return await launchUrl(smsUri);
      } else {
        debugPrint('Could not launch SMS URL: $smsUri');
        return false;
      }
    } catch (e) {
      debugPrint('Error launching SMS: $e');
      return false;
    }
  }

  Future<bool> sendWhatsApp({
    required String phoneNumber,
    required String message,
  }) async {
    final cleanPhone = phoneNumber.replaceAll(RegExp(r'[^\d]'), '');
    final url = Uri.parse("https://wa.me/$cleanPhone?text=${Uri.encodeComponent(message)}");
    
    if (await canLaunchUrl(url)) {
      return await launchUrl(url, mode: LaunchMode.externalApplication);
    } else {
      debugPrint('Could not launch WhatsApp URL: $url');
      return false;
    }
  }
}
