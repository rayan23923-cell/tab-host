import 'dart:io';
import 'dart:typed_data';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis/gmail/v1.dart' as gmail;
import 'package:extension_google_sign_in_as_googleapis_auth/extension_google_sign_in_as_googleapis_auth.dart';
import 'package:flutter/foundation.dart';
import 'dart:convert';

class GoogleDriveService {
  final GoogleSignIn _googleSignIn = GoogleSignIn(
    serverClientId: '829573136864-8ama2ivh1mnf26lt0aqugclm8p24g01i.apps.googleusercontent.com',
    scopes: [
      drive.DriveApi.driveFileScope,
      drive.DriveApi.driveAppdataScope,
      gmail.GmailApi.gmailSendScope,
    ],
  );

  GoogleSignInAccount? _currentUser;
  GoogleSignInAccount? get currentUser => _currentUser;

  Future<bool> signIn() async {
    try {
      // Try silent sign in first
      _currentUser = await _googleSignIn.signInSilently();
      if (_currentUser == null) {
        _currentUser = await _googleSignIn.signIn();
      }
      return _currentUser != null;
    } catch (e) {
      debugPrint('Google Sign-In CRITICAL Error: $e');
      if (e is Exception) {
        debugPrint('Error Type: ${e.runtimeType}');
      }
      return false;
    }
  }

  Future<void> signOut() async {
    await _googleSignIn.signOut();
    _currentUser = null;
  }

  Future<drive.DriveApi?> _getDriveApi() async {
    if (_currentUser == null) {
      // Only try silent sign in here. Interactive must be triggered by user action.
      _currentUser = await _googleSignIn.signInSilently();
      if (_currentUser == null) return null;
    }

    final httpClient = await _googleSignIn.authenticatedClient();
    if (httpClient == null) return null;

    return drive.DriveApi(httpClient);
  }

  Future<String?> uploadFile(File file) async {
    try {
      final driveApi = await _getDriveApi();
      if (driveApi == null) return null;

      final driveFile = drive.File();
      driveFile.name = file.path.split(Platform.pathSeparator).last;
      
      final media = drive.Media(file.openRead(), file.lengthSync());
      
      final result = await driveApi.files.create(driveFile, uploadMedia: media);
      debugPrint('File uploaded to Google Drive: ${result.id}');
      
      // Make it public so NetworkImage can access it without auth headers
      if (result.id != null) {
        await makeFilePublic(result.id!);
      }
      
      return result.id;
    } catch (e) {
      debugPrint('Google Drive Upload Error: $e');
      return null;
    }
  }

  Future<void> makeFilePublic(String fileId) async {
    try {
      final driveApi = await _getDriveApi();
      if (driveApi == null) return;

      final permission = drive.Permission();
      permission.role = 'reader';
      permission.type = 'anyone';
      
      await driveApi.permissions.create(permission, fileId);
      debugPrint('File $fileId is now public');
    } catch (e) {
      debugPrint('Error making file public: $e');
    }
  }

  Future<List<drive.File>> listBackups() async {
    try {
      final driveApi = await _getDriveApi();
      if (driveApi == null) return [];

      final fileList = await driveApi.files.list(
        q: "name contains 'clinic_backup_'",
        spaces: 'drive,appDataFolder',
        $fields: 'files(id, name, size, createdTime, mimeType)',
      );
      
      debugPrint('Google Drive List: Found ${fileList.files?.length ?? 0} files');
      // Log details of found files for debugging
      fileList.files?.forEach((f) => debugPrint('File: ${f.name} (ID: ${f.id})'));
      
      return fileList.files ?? [];
    } catch (e) {
      debugPrint('Google Drive List Error: $e');
      return [];
    }
  }

  Future<File?> downloadFile(String fileId, String fileName) async {
    try {
      final driveApi = await _getDriveApi();
      if (driveApi == null) return null;

      final drive.Media media = await driveApi.files.get(
        fileId, 
        downloadOptions: drive.DownloadOptions.fullMedia
      ) as drive.Media;

      final appDir = await Directory.systemTemp.createTemp();
      final file = File('${appDir.path}/$fileName');
      
      final List<int> dataStore = [];
      await for (final data in media.stream) {
        dataStore.addAll(data);
      }
      await file.writeAsBytes(dataStore);
      return file;
    } catch (e) {
      debugPrint('Google Drive Download Error: $e');
      return null;
    }
  }

  Future<Uint8List?> downloadFileBytes(String fileId) async {
    try {
      final driveApi = await _getDriveApi();
      if (driveApi == null) return null;

      final drive.Media media = await driveApi.files.get(
        fileId, 
        downloadOptions: drive.DownloadOptions.fullMedia
      ) as drive.Media;

      final List<int> dataStore = [];
      await for (final data in media.stream) {
        dataStore.addAll(data);
      }
      return Uint8List.fromList(dataStore);
    } catch (e) {
      debugPrint('Google Drive Download Bytes Error: $e');
      return null;
    }
  }

  Future<bool> sendEmail(String to, String subject, String body) async {
    try {
      if (_currentUser == null) {
        _currentUser = await _googleSignIn.signInSilently();
        if (_currentUser == null) return false;
      }

      final httpClient = await _googleSignIn.authenticatedClient();
      if (httpClient == null) return false;

      final gmailApi = gmail.GmailApi(httpClient);
      
      // Construct the raw email message
      final String message = 
        'To: $to\n'
        'Subject: $subject\n'
        'Content-Type: text/plain; charset="UTF-8"\n\n'
        '$body';
      
      final String encodedMessage = base64Url.encode(utf8.encode(message));
      final gmail.Message emailMessage = gmail.Message();
      emailMessage.raw = encodedMessage;

      await gmailApi.users.messages.send(emailMessage, 'me');
      debugPrint('Email sent successfully via Gmail API');
      return true;
    } catch (e) {
      debugPrint('Gmail Send Error: $e');
      return false;
    }
  }
}
