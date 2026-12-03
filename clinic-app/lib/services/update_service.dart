import 'dart:io' hide Platform;
import '../platform/platform.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:extension_google_sign_in_as_googleapis_auth/extension_google_sign_in_as_googleapis_auth.dart';
import '../models/app_version.dart';

class UpdateService {
  // Getter, not a field initializer — see the same note in FirebaseSyncService.
  FirebaseFirestore get _firestore => FirebaseFirestore.instance;
  
  /// Get the current platform name
  String get currentPlatform {
    if (kIsWeb) return 'web';
    if (Platform.isWindows) return 'windows';
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    if (Platform.isMacOS) return 'macos';
    if (Platform.isLinux) return 'linux';
    return 'unknown';
  }

  /// Get current app version info
  Future<PackageInfo> getCurrentVersion() async {
    return await PackageInfo.fromPlatform();
  }

  /// Check if an update is available
  Future<AppVersion?> checkForUpdate() async {
    try {
      // Get current version
      final packageInfo = await getCurrentVersion();
      final currentVersion = packageInfo.version;
      final currentBuildNumber = int.tryParse(packageInfo.buildNumber) ?? 0;

      debugPrint('UpdateService: Current version: $currentVersion ($currentBuildNumber)');
      debugPrint('UpdateService: Checking for updates on platform: $currentPlatform');

      // Fetch latest version from Firebase
      final doc = await _firestore
          .collection('app_versions')
          .doc(currentPlatform)
          .get();

      if (!doc.exists) {
        debugPrint('UpdateService: No version info found for $currentPlatform');
        return null;
      }

      final latestVersion = AppVersion.fromJson(doc.data()!);
      debugPrint('UpdateService: Latest version: ${latestVersion.version} (${latestVersion.buildNumber})');

      // Compare versions
      if (latestVersion.isNewerThan(currentVersion, currentBuildNumber)) {
        debugPrint('UpdateService: Update available!');
        return latestVersion;
      }

      debugPrint('UpdateService: App is up to date');
      return null;
    } catch (e) {
      debugPrint('UpdateService: Error checking for update: $e');
      return null;
    }
  }

  /// Get the latest version info without comparison
  Future<AppVersion?> getLatestVersion() async {
    try {
      final doc = await _firestore
          .collection('app_versions')
          .doc(currentPlatform)
          .get();

      if (!doc.exists) return null;
      return AppVersion.fromJson(doc.data()!);
    } catch (e) {
      debugPrint('UpdateService: Error getting latest version: $e');
      return null;
    }
  }

  /// Listen for version updates in real-time
  Stream<AppVersion?> watchForUpdates() {
    return _firestore
        .collection('app_versions')
        .doc(currentPlatform)
        .snapshots()
        .map((snapshot) {
      if (!snapshot.exists) return null;
      return AppVersion.fromJson(snapshot.data()!);
    });
  }

  /// Save version info to Firebase (Super Admin only)
  Future<void> publishVersion(AppVersion version) async {
    try {
      await _firestore
          .collection('app_versions')
          .doc(version.platform)
          .set(version.toJson());
      
      debugPrint('UpdateService: Published version ${version.version} for ${version.platform}');
    } catch (e) {
      debugPrint('UpdateService: Error publishing version: $e');
      rethrow;
    }
  }

  /// Download file from Google Drive with progress callback
  Future<File?> downloadUpdate(String fileId, String fileName, Function(double) onProgress) async {
    try {
      final driveApi = await _getDriveApi();
      if (driveApi == null) return null;

      final drive.Media media = await driveApi.files.get(
        fileId, 
        downloadOptions: drive.DownloadOptions.fullMedia
      ) as drive.Media;

      final tempDir = await getTemporaryDirectory();
      final file = File('${tempDir.path}/$fileName');
      
      if (await file.exists()) await file.delete();

      final List<int> dataStore = [];
      int downloaded = 0;
      final total = media.length ?? 0;

      await for (final data in media.stream) {
        dataStore.addAll(data);
        downloaded += data.length;
        if (total > 0) {
          onProgress(downloaded / total);
        }
      }

      await file.writeAsBytes(dataStore);
      return file;
    } catch (e) {
      debugPrint('UpdateService: Download Error: $e');
      return null;
    }
  }

  Future<drive.DriveApi?> _getDriveApi() async {
    final googleSignIn = GoogleSignIn(
      serverClientId: '829573136864-8ama2ivh1mnf26lt0aqugclm8p24g01i.apps.googleusercontent.com',
      scopes: [drive.DriveApi.driveFileScope],
    );
    
    final account = await googleSignIn.signInSilently();
    if (account == null) return null;

    final client = await googleSignIn.authenticatedClient();
    if (client == null) return null;

    return drive.DriveApi(client);
  }
}
