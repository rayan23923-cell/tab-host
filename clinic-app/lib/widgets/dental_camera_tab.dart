import 'dart:io';
import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../providers/l10n_provider.dart';
import '../providers/patient_provider.dart';
import '../providers/permission_provider.dart';

const _anesokPackage = 'com.i4season.ypc_endscop';
// The generic ACTION_MAIN + CATEGORY_LAUNCHER + package intent fails to resolve on at least one
// tested device (Honor/MagicOS) even though this activity's own manifest declares that exact
// filter — a device-level resolution quirk, not something this app can fix. Targeting the
// component directly works reliably, so try that first and only fall back to the implicit intent
// (in case a future ANESOK release renames this activity) before giving up to the store listing.
// android_intent_plus builds `new ComponentName(package, componentName)` from these two fields
// separately — componentName must be just the class name, NOT a "package/Class" combined string.
const _anesokLauncherClass = 'com.i4season.bkCamera.uirelated.functionpage.initpage.InitPageActivity';

/// A "bridge" to the ANESOK WiFi dental camera (model 401 and similar — see the manual's
/// `com.i4season.ypc_endscop` package), not a live video feed embedded in this app.
///
/// The camera speaks a proprietary WiFi protocol with no public documentation — a genuine
/// reverse-engineering project for this vendor's USB models exists, but explicitly does not
/// cover the WiFi variant this device uses, and nothing public covers it either. Faking a
/// protocol implementation without ever having tested it against real hardware would very likely
/// just fail silently for the doctor relying on it, which is worse than not building it — so
/// this instead makes the *existing* two-app workflow (open ANESOK, shoot, switch back, find the
/// file, re-upload) as short as it can be without that protocol knowledge: one tap opens the
/// camera app directly, one tap after shooting pulls the fresh photo(s) straight into this
/// patient's record via the same upload path the regular Photos tab uses.
///
/// UPDATE: the protocol has since been reverse-engineered and a real live-preview tab exists
/// (`AnesokLiveCameraTab`, backed by `services/anesok_camera`). This bridge stays as a fallback for
/// when the native tab cannot reach the camera (e.g. a different camera model).
///
/// This bridge's "open the vendor app" button only makes sense on Android: i4season's iOS app
/// ("Sup-Anesok") is for their USB endoscope line, a wired accessory connection unrelated to the
/// WiFi camera this tab targets, so it is hidden there in favor of the gallery-import fallback
/// (or, ideally, `AnesokLiveCameraTab`, which works on iOS since it talks to the camera directly).
class DentalCameraTab extends StatefulWidget {
  final String patientId;
  const DentalCameraTab({super.key, required this.patientId});

  @override
  State<DentalCameraTab> createState() => _DentalCameraTabState();
}

class _DentalCameraTabState extends State<DentalCameraTab> {
  final _picker = ImagePicker();
  bool _importing = false;

  Future<void> _openAnesokApp(BuildContext context) async {
    final l10n = context.read<L10nProvider>();
    if (Platform.isAndroid) {
      try {
        await const AndroidIntent(package: _anesokPackage, componentName: _anesokLauncherClass).launch();
        return;
      } catch (_) {
        // Fall through and try the generic launch below.
      }
      try {
        await const AndroidIntent(
          action: 'android.intent.action.MAIN',
          category: 'android.intent.category.LAUNCHER',
          package: _anesokPackage,
        ).launch();
        return;
      } catch (_) {
        // Not installed, or the platform refused the launch — fall through to the store listing.
      }
    }

    final marketUri = Uri.parse('market://details?id=$_anesokPackage');
    final webUri = Uri.parse('https://play.google.com/store/apps/details?id=$_anesokPackage');
    if (await canLaunchUrl(marketUri)) {
      await launchUrl(marketUri);
    } else {
      await launchUrl(webUri, mode: LaunchMode.externalApplication);
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.translate('anesok_not_installed'))));
    }
  }

  Future<void> _importFromGallery(BuildContext context) async {
    final l10n = context.read<L10nProvider>();
    final List<XFile> images = await _picker.pickMultiImage();
    if (images.isEmpty || !context.mounted) return;

    setState(() => _importing = true);
    final provider = context.read<PatientProvider>();
    for (final image in images) {
      await provider.uploadImage(widget.patientId, File(image.path));
    }
    if (context.mounted) {
      setState(() => _importing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${l10n.translate('photos_imported')}: ${images.length}')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final canModify = context.watch<PermissionProvider>().canModifyData;
    // i4season does publish an iOS app ("Sup-Anesok", App Store id 1633412853) but it manages
    // their USB endoscope line over a wired accessory connection — a different product from the
    // ANESOK-401 WiFi dental camera this tab bridges to (which this app instead reaches directly
    // over UDP; see AnesokLiveCameraTab). Opening that app would not help a doctor holding this
    // WiFi camera, so only the gallery-import fallback applies on iOS.
    final isAndroid = !kIsWeb && Platform.isAndroid;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.videocam_outlined, size: 72, color: Colors.indigo),
              const SizedBox(height: 16),
              Text(
                l10n.translate(isAndroid ? 'dental_camera_instructions' : 'dental_camera_instructions_ios'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 15, color: Colors.black54),
              ),
              const SizedBox(height: 32),
              if (isAndroid) ...[
                ElevatedButton.icon(
                  onPressed: canModify ? () => _openAnesokApp(context) : null,
                  icon: const Icon(Icons.videocam),
                  label: Text(l10n.translate('open_anesok_camera')),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.indigo,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(280, 48),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              OutlinedButton.icon(
                onPressed: canModify && !_importing ? () => _importFromGallery(context) : null,
                icon: _importing
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.add_photo_alternate_outlined),
                label: Text(l10n.translate('import_captured_photos')),
                style: OutlinedButton.styleFrom(minimumSize: const Size(280, 48)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
