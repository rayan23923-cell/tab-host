import 'dart:io';
import 'package:flutter/material.dart';
import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import '../models/app_version.dart';
import '../services/google_drive_service.dart';
import '../services/update_service.dart';

class UpdateAdminProvider with ChangeNotifier {
  final GoogleDriveService _googleDrive = GoogleDriveService();
  final UpdateService _updateService = UpdateService();

  File? _selectedFile;
  String _version = "";
  int _buildNumber = 0;
  String _releaseNotes = "";
  String _platform = "windows";
  bool _isMandatory = false;
  
  bool _isUploading = false;
  double _uploadProgress = 0.0;
  String? _errorMessage;
  String? _successMessage;

  // Getters
  File? get selectedFile => _selectedFile;
  String get version => _version;
  int get buildNumber => _buildNumber;
  String get releaseNotes => _releaseNotes;
  String get platform => _platform;
  bool get isMandatory => _isMandatory;
  bool get isUploading => _isUploading;
  double get uploadProgress => _uploadProgress;
  String? get errorMessage => _errorMessage;
  String? get successMessage => _successMessage;

  // Setters
  void setVersion(String value) { _version = value; notifyListeners(); }
  void setBuildNumber(int value) { _buildNumber = value; notifyListeners(); }
  void setReleaseNotes(String value) { _releaseNotes = value; notifyListeners(); }
  void setPlatform(String value) { _platform = value; notifyListeners(); }
  void setIsMandatory(bool value) { _isMandatory = value; notifyListeners(); }

  Future<void> pickFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['exe', 'msix', 'apk'],
    );

    if (result != null && result.files.single.path != null) {
      _selectedFile = File(result.files.single.path!);
      _errorMessage = null;
      notifyListeners();
    }
  }

  Future<String> _calculateChecksum(File file) async {
    final bytes = await file.readAsBytes();
    return sha256.convert(bytes).toString();
  }

  Future<void> uploadAndPublish() async {
    if (_selectedFile == null) {
      _errorMessage = "Please select a file first";
      notifyListeners();
      return;
    }

    if (_version.isEmpty) {
      _errorMessage = "Please enter a version number";
      notifyListeners();
      return;
    }

    _isUploading = true;
    _uploadProgress = 0.0;
    _errorMessage = null;
    _successMessage = null;
    notifyListeners();

    try {
      // 1. Sign in to Google if needed
      final signedIn = await _googleDrive.signIn();
      if (!signedIn) {
        throw Exception("Failed to sign in to Google Drive");
      }

      // 2. Calculate Checksum
      final checksum = await _calculateChecksum(_selectedFile!);

      // 3. Upload to Google Drive
      // For now using simple upload, progress tracking can be added later if needed
      // but showing 50% for "Uploaded" state
      _uploadProgress = 0.2;
      notifyListeners();

      final driveFileId = await _googleDrive.uploadFile(_selectedFile!);
      if (driveFileId == null) {
        throw Exception("Failed to upload file to Google Drive");
      }

      _uploadProgress = 0.7;
      notifyListeners();

      // 4. Create AppVersion object
      final appVersion = AppVersion(
        version: _version,
        buildNumber: _buildNumber,
        downloadUrl: driveFileId, // We store the ID, client will resolve it or use direct link
        releaseNotes: _releaseNotes,
        releaseDate: DateTime.now(),
        fileSizeBytes: await _selectedFile!.length(),
        platform: _platform,
        isMandatory: _isMandatory,
        checksum: checksum,
      );

      // 5. Publish to Firebase
      await _updateService.publishVersion(appVersion);

      _uploadProgress = 1.0;
      _successMessage = "Successfully published version ${_version}";
      _selectedFile = null; // Clear after success
    } catch (e) {
      _errorMessage = e.toString();
      debugPrint("Upload Error: $e");
    } finally {
      _isUploading = false;
      notifyListeners();
    }
  }

  void resetMessages() {
    _errorMessage = null;
    _successMessage = null;
    notifyListeners();
  }
}
