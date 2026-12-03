import 'dart:async';
import 'dart:io' hide Platform;
import '../platform/platform.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';
import '../models/app_version.dart';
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

  UpdateStatus get status => _status;
  AppVersion? get availableUpdate => _availableUpdate;
  PackageInfo? get currentVersion => _currentVersion;
  String? get errorMessage => _errorMessage;
  double get downloadProgress => _downloadProgress;
  bool get hasUpdate => _availableUpdate != null;
  bool get isMandatoryUpdate => _availableUpdate?.isMandatory ?? false;

  UpdateProvider() {
    _init();
  }

  Future<void> _init() async {
    // Get current version
    _currentVersion = await _updateService.getCurrentVersion();
    notifyListeners();

    // Start listening for updates
    _startListeningForUpdates();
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
    super.dispose();
  }
}
