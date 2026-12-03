import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';
import '../models/app_version.dart';
import '../services/apk_update_feed.dart';
import '../services/app_edition.dart';
import '../services/update_service.dart';

enum UpdateStatus {
  idle,
  checking,
  available,
  downloading,
  downloaded,
  installing,
  upToDate,
  error,
}

class UpdateProvider with ChangeNotifier {
  final UpdateService _updateService = UpdateService();
  
  UpdateStatus _status = UpdateStatus.idle;
  AppVersion? _availableUpdate;
  PackageInfo? _currentVersion;
  String? _errorMessage;
  double _downloadProgress = 0.0;
  StreamSubscription? _updateStreamSub;
  Timer? _feedTimer;
  File? _downloadedApk;
  bool _dismissed = false;

  /// Android gets its updates from the release feed (our server, then GitHub); other platforms
  /// keep the Firestore document.
  bool get _useFeed => !kIsWeb && Platform.isAndroid;

  /// The banner was closed for this run of the app (only for an update that isn't mandatory).
  bool get bannerDismissed => _dismissed && !isMandatoryUpdate;

  UpdateStatus get status => _status;
  AppVersion? get availableUpdate => _availableUpdate;
  PackageInfo? get currentVersion => _currentVersion;
  String? get errorMessage => _errorMessage;
  double get downloadProgress => _downloadProgress;
  bool get hasUpdate => _availableUpdate != null;

  String? _targetEdition;

  /// The edition the next update installs (Android only).
  String? get targetEdition => _targetEdition;

  /// Picks the edition for this device and checks for it at once.
  Future<void> switchEdition(String edition) async {
    await AppEdition.choose(edition);
    _availableUpdate = null;
    _downloadedApk = null;
    await _checkFeed();
  }

  static String editionNote(String edition) => edition == AppEdition.clinic
      ? 'هذا التحديث يحوّل الجهاز إلى نسخة «عيادة فقط» (بدون السيرفر). بياناته تبقى كما هي.\nThis update moves the device to the clinic-only edition (no server). Its data stays.'
      : 'هذا التحديث يحوّل الجهاز إلى نسخة «عيادة + سيرفر». بياناته تبقى كما هي.\nThis update moves the device to the clinic + server edition. Its data stays.';
  bool get isMandatoryUpdate => _availableUpdate?.isMandatory ?? false;

  UpdateProvider() {
    _init();
  }

  Future<void> _init() async {
    // Get current version
    _currentVersion = await _updateService.getCurrentVersion();
    notifyListeners();

    if (_useFeed) {
      await _checkFeed(silent: true);
      _feedTimer = Timer.periodic(const Duration(hours: 6), (_) => _checkFeed(silent: true));
      return;
    }
    // Start listening for updates
    _startListeningForUpdates();
  }

  Future<void> _checkFeed({bool silent = false}) async {
    if (_status == UpdateStatus.downloading || _status == UpdateStatus.installing) return;
    if (!silent) {
      _status = UpdateStatus.checking;
      _errorMessage = null;
      notifyListeners();
    }
    final edition = await AppEdition.target();
    final installed = await AppEdition.current();
    var latest = await ApkUpdateFeed.fetchLatest(edition: edition);
    final current = _currentVersion;
    final currentBuild = int.tryParse(current?.buildNumber ?? '') ?? 0;
    // Moving to the other edition installs it even at the same version.
    final switching = edition != installed;
    if (latest != null && switching) {
      latest = latest.copyWith(releaseNotes: [editionNote(edition), latest.releaseNotes].where((s) => s.isNotEmpty).join('\n\n'));
    }
    _targetEdition = edition;
    if (latest != null && current != null && (latest.isNewerThan(current.version, currentBuild) || (switching && latest.buildNumber >= currentBuild))) {
      if (_availableUpdate?.buildNumber != latest.buildNumber) {
        _availableUpdate = latest;
        _downloadedApk = null;
        _status = UpdateStatus.available;
      }
    } else if (!silent) {
      _status = latest == null ? UpdateStatus.error : UpdateStatus.upToDate;
      _errorMessage = latest == null ? 'offline' : null;
    }
    notifyListeners();
  }

  void _startListeningForUpdates() {
    _updateStreamSub?.cancel();
    _updateStreamSub = _updateService.watchForUpdates().listen((latestVersion) {
      if (latestVersion != null && _currentVersion != null) {
        final currentBuildNumber = int.tryParse(_currentVersion!.buildNumber) ?? 0;
        
        if (latestVersion.isNewerThan(_currentVersion!.version, currentBuildNumber)) {
          _availableUpdate = latestVersion;
          _status = UpdateStatus.available;
          notifyListeners();
        }
      }
    });
  }

  /// Manually check for updates
  Future<void> checkForUpdate() async {
    if (_useFeed) return _checkFeed();
    _status = UpdateStatus.checking;
    _errorMessage = null;
    notifyListeners();

    try {
      final update = await _updateService.checkForUpdate();
      
      if (update != null) {
        _availableUpdate = update;
        _status = UpdateStatus.available;
      } else {
        _status = UpdateStatus.upToDate;
      }
    } catch (e) {
      _status = UpdateStatus.error;
      _errorMessage = e.toString();
      debugPrint('UpdateProvider: Error checking for update: $e');
    }

    notifyListeners();
  }

  /// Download the update
  Future<void> downloadUpdate() async {
    if (_availableUpdate == null) return;

    _status = UpdateStatus.downloading;
    _downloadProgress = 0.0;
    _errorMessage = null;
    notifyListeners();

    if (_useFeed) {
      try {
        _downloadedApk = await ApkUpdateFeed.download(_availableUpdate!, (p) {
          _downloadProgress = p;
          notifyListeners();
        });
        _status = UpdateStatus.downloaded;
      } catch (e) {
        _status = UpdateStatus.error;
        _errorMessage = '$e'.contains('checksum') ? 'checksum' : 'download';
      }
      notifyListeners();
      return;
    }

    try {
      final fileName = 'update_${_availableUpdate!.version}.exe';
      final file = await _updateService.downloadUpdate(
        _availableUpdate!.downloadUrl, 
        fileName, 
        (progress) {
          _downloadProgress = progress;
          notifyListeners();
        }
      );

      if (file == null) {
        throw Exception("Download failed");
      }

      // Verify Checksum
      _status = UpdateStatus.checking; // Using checking status for verification
      notifyListeners();

      final bytes = await file.readAsBytes();
      final actualChecksum = sha256.convert(bytes).toString();

      if (actualChecksum != _availableUpdate!.checksum) {
        throw Exception("Checksum verification failed. The file may be corrupted.");
      }

      _status = UpdateStatus.downloaded;
      notifyListeners();
    } catch (e) {
      _status = UpdateStatus.error;
      _errorMessage = e.toString();
      notifyListeners();
    }
  }

  /// Install the update (Silent on Windows)
  Future<void> installUpdate() async {
    if (_status != UpdateStatus.downloaded || _availableUpdate == null) return;

    if (_useFeed) {
      final apk = _downloadedApk;
      if (apk == null) return;
      if (!await ApkUpdateFeed.canInstall()) {
        // Android asks once to allow installs from this app; the button is pressed again after.
        _errorMessage = 'permission';
        notifyListeners();
        await ApkUpdateFeed.openInstallSettings();
        return;
      }
      _errorMessage = null;
      try {
        await ApkUpdateFeed.install(apk);
      } catch (e) {
        _status = UpdateStatus.error;
        _errorMessage = 'install';
      }
      notifyListeners();
      return;
    }

    _status = UpdateStatus.installing;
    notifyListeners();

    try {
      final fileName = 'update_${_availableUpdate!.version}.exe';
      final tempDir = await getTemporaryDirectory();
      final downloadedFile = File('${tempDir.path}/$fileName');
      
      if (!await downloadedFile.exists()) {
        throw Exception("Downloaded file not found");
      }

      if (Platform.isWindows) {
        await _performWindowsUpdate(downloadedFile);
      } else {
        // For Android, we can use open_file or similar (out of scope for now as requested Windows first)
        throw Exception("Silent update is currently only supported on Windows.");
      }
    } catch (e) {
      _status = UpdateStatus.error;
      _errorMessage = e.toString();
      notifyListeners();
    }
  }

  Future<void> _performWindowsUpdate(File downloadedFile) async {
    final currentExePath = Platform.resolvedExecutable;
    final tempDir = await getTemporaryDirectory();
    final scriptPath = '${tempDir.path}/update_installer.ps1';
    
    // Create the PowerShell script
    final scriptContent = '''
\$oldExe = "${currentExePath}"
\$newExe = "${downloadedFile.path}"

# Wait for app to close
Start-Sleep -Seconds 2

# Try to replace executable
try {
    Copy-Item -Path \$newExe -Destination \$oldExe -Force -ErrorAction Stop
    Start-Process \$oldExe
} catch {
    Write-Error "Failed to replace executable: \${_}"
}
''';

    await File(scriptPath).writeAsString(scriptContent);

    // Launch PowerShell script in a detached process
    await Process.start(
      'powershell.exe',
      ['-ExecutionPolicy', 'Bypass', '-File', scriptPath],
      mode: ProcessStartMode.detached,
    );

    // Close the current application gracefully
    exit(0);
  }

  /// Dismiss the update notification (only if not mandatory)
  void dismissUpdate() {
    if (_useFeed) {
      _dismissed = true;
      notifyListeners();
      return;
    }
    if (!isMandatoryUpdate) {
      _status = UpdateStatus.idle;
      _availableUpdate = null;
      notifyListeners();
    }
  }

  /// Reset to idle state
  void reset() {
    _status = UpdateStatus.idle;
    _availableUpdate = null;
    _errorMessage = null;
    _downloadProgress = 0.0;
    notifyListeners();
  }

  @override
  void dispose() {
    _updateStreamSub?.cancel();
    _feedTimer?.cancel();
    super.dispose();
  }
}
