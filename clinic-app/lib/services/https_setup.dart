import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/api_config.dart';

/// The server's page that installs the clinic's HTTPS certificate on a device
/// (clinic-system `HttpsSetupRoutes.kt`). It is served over plain HTTP too, because a device
/// that does not trust the certificate yet cannot open the HTTPS address.
class HttpsSetup {
  static Uri pageUri() {
    final base = kIsWeb ? Uri.base.origin : ApiConfig.baseUrl;
    return Uri.parse('${base.replaceAll(RegExp(r'/+$'), '')}/https-setup');
  }

  /// True when the web version was opened over plain HTTP, i.e. the browser shows "not secure".
  static bool get webIsInsecure => kIsWeb && Uri.base.scheme == 'http';

  static Future<bool> open() => launchUrl(
        pageUri(),
        mode: LaunchMode.externalApplication,
        webOnlyWindowName: '_blank',
      );
}
