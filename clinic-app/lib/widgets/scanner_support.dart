import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';

import '../platform/platform.dart';
import '../providers/l10n_provider.dart';

/// Whether this device can read codes with a camera: phones, tablets, Macs, and the browser
/// version (Chrome/Edge/Safari/Firefox on a phone, tablet or a PC with a webcam). On Windows a
/// USB barcode reader types into the text field instead.
bool get cameraScanAvailable => kIsWeb || Platform.isAndroid || Platform.isIOS || Platform.isMacOS;

/// Browsers only open the camera on a secure page: https, or the machine itself (localhost).
/// Opening the clinic as http://(ip):8080 from another device blocks the camera.
bool get webCameraBlockedByHttp {
  if (!kIsWeb) return false;
  final uri = Uri.base;
  if (uri.scheme == 'https') return false;
  final h = uri.host;
  return !(h == 'localhost' || h == '127.0.0.1' || h == '::1' || h.endsWith('.localhost'));
}

/// The secure address to use instead, assuming the clinic server's usual HTTPS port.
String get webSecureAddressHint {
  final uri = Uri.base;
  return 'https://${uri.host}:8443';
}

bool _arabic(BuildContext context) {
  try {
    return Provider.of<L10nProvider>(context, listen: false).isArabic;
  } catch (_) {
    return Directionality.maybeOf(context) == TextDirection.rtl;
  }
}

/// Shown in place of the camera picture when it could not start, with a plain reason and what
/// to do about it. The text field for typing or a USB reader stays usable below it.
class ScannerErrorView extends StatelessWidget {
  final MobileScannerException? error;
  final VoidCallback? onRetry;

  const ScannerErrorView({super.key, this.error, this.onRetry});

  @override
  Widget build(BuildContext context) {
    final ar = _arabic(context);
    String title;
    String body;
    IconData icon = Icons.no_photography_outlined;
    if (webCameraBlockedByHttp) {
      icon = Icons.lock_outline;
      title = ar ? 'الكاميرا تحتاج اتصالاً آمناً' : 'The camera needs a secure connection';
      body = ar
          ? 'المتصفح لا يفتح الكاميرا على http. افتح العيادة من العنوان الآمن:\n$webSecureAddressHint\nأو اكتب الرمز أو استخدم قارئ باركود USB في الحقل بالأسفل.'
          : 'Browsers block the camera over http. Open the clinic at the secure address:\n$webSecureAddressHint\nor type the code / use a USB barcode reader in the field below.';
    } else {
      switch (error?.errorCode) {
        case MobileScannerErrorCode.permissionDenied:
          icon = Icons.videocam_off_outlined;
          title = ar ? 'لم يُسمح باستخدام الكاميرا' : 'Camera permission was refused';
          body = kIsWeb
              ? (ar
                  ? 'اضغط على رمز القفل بجانب العنوان في المتصفح، واسمح بالكاميرا لهذا الموقع ثم أعد المحاولة.'
                  : 'Tap the lock icon next to the address, allow the camera for this site, then retry.')
              : (ar ? 'اسمح للتطبيق باستخدام الكاميرا من إعدادات الجهاز.' : 'Allow camera access for the app in the device settings.');
        case MobileScannerErrorCode.unsupported:
          title = ar ? 'لا توجد كاميرا متاحة' : 'No camera available';
          body = ar
              ? 'هذا الجهاز أو المتصفح لا يوفّر كاميرا. اكتب الرمز أو استخدم قارئ باركود USB في الحقل بالأسفل.'
              : 'This device or browser has no usable camera. Type the code or use a USB barcode reader below.';
        default:
          title = ar ? 'تعذّر تشغيل الكاميرا' : 'Could not start the camera';
          body = ar
              ? 'قد تكون الكاميرا مستخدمة في برنامج آخر أو غير موصولة. أغلق البرامج الأخرى وأعد المحاولة، أو اكتب الرمز بالأسفل.'
              : 'The camera may be busy in another program or unplugged. Close other apps and retry, or type the code below.';
      }
    }
    return Container(
      color: Colors.black,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(24),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white70, size: 56),
            const SizedBox(height: 14),
            Text(title,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            SelectableText(body, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, height: 1.5)),
            if (onRetry != null && !webCameraBlockedByHttp) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: Text(ar ? 'إعادة المحاولة' : 'Retry'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
