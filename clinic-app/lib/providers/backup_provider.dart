import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as path;
import '../services/google_drive_service.dart';
import '../services/firebase_sync_service.dart';
import 'router_provider.dart';

class BackupProvider with ChangeNotifier {
  bool _isLoading = false;
  String? _lastBackupPath;
  DateTime? _lastBackupTime;
  final GoogleDriveService _googleDrive = GoogleDriveService();
  final FirebaseSyncService _firebaseSync = FirebaseSyncService();

  BackupProvider() {
    // Try to sign in silently on startup
    _googleDrive.signIn(); 
  }

  bool get isLoading => _isLoading;
  String? get lastBackupPath => _lastBackupPath;
  DateTime? get lastBackupTime => _lastBackupTime;

  List<BackupItem> _availableBackups = [];
  List<BackupItem> get availableBackups => _availableBackups;

  String? get googleAccount => _googleDrive.currentUser?.email;

  Future<bool> signInGoogle() async {
    final success = await _googleDrive.signIn();
    notifyListeners();
    return success;
  }

  Future<bool> createBackup(RouterProvider routerProvider) async {
    _isLoading = true;
    notifyListeners();

    try {
      final prefs = await SharedPreferences.getInstance();
      final keys = prefs.getKeys();
      final Map<String, dynamic> backupData = {};
      
      for (var key in keys) {
        backupData[key] = prefs.get(key);
      }

      final String jsonString = jsonEncode(backupData);
      
      // Local Save
      final appDir = await getApplicationDocumentsDirectory();
      final String fileName = 'clinic_backup_${DateTime.now().millisecondsSinceEpoch}.json';
      final String localPath = path.join(appDir.path, fileName);
      final File localFile = File(localPath);
      await localFile.writeAsString(jsonString);

      _lastBackupPath = localPath;
      _lastBackupTime = DateTime.now();
      // MikroTik Save
      if (routerProvider.isConnected) {
        await routerProvider.uploadFile(localFile);
      }

      // Google Drive Save
      final String? driveFileId = await _googleDrive.uploadFile(localFile);
      if (driveFileId != null) {
        // Bind with Firebase
        await _firebaseSync.syncData('backups', driveFileId, {
          'id': driveFileId,
          'name': fileName,
          'driveFileId': driveFileId,
          'createdAt': DateTime.now().toIso8601String(),
          'type': 'full_backup',
          'size': await localFile.length(),
        });
      }

      _lastBackupPath = localPath;
      _lastBackupTime = DateTime.now();

      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('Backup Error: $e');
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<void> fetchBackups(RouterProvider routerProvider) async {
    _isLoading = true;
    notifyListeners();
    
    _availableBackups = [];
    
    // 1. Local Backups
    try {
      final appDir = await getApplicationDocumentsDirectory();
      final files = appDir.listSync();
      for (var entity in files) {
        if (entity is File && path.basename(entity.path).startsWith('clinic_backup_')) {
          _availableBackups.add(BackupItem(
            name: path.basename(entity.path),
            path: entity.path,
            isLocal: true,
            date: entity.lastModifiedSync(),
          ));
        }
      }
    } catch (e) {
      debugPrint('Error fetching local backups: $e');
    }

    // 2. MikroTik Backups
    if (routerProvider.isConnected) {
      try {
        final matches = routerProvider.files.where((f) => f.name.startsWith('clinic_backup_'));
        for (var file in matches) {
          DateTime date = DateTime.now(); 
          try {
             final timestamp = int.parse(file.name.split('_')[2].split('.')[0]);
             date = DateTime.fromMillisecondsSinceEpoch(timestamp);
          } catch (_) {}
          
          _availableBackups.add(BackupItem(
            name: file.name,
            path: file.name,
            isLocal: false,
            date: date,
            size: file.size,
          ));
        }
      } catch (e) {
        debugPrint('Error fetching remote backups: $e');
      }
    }

    // 3. Google Drive Backups
    try {
      final googleFiles = await _googleDrive.listBackups();
      for (var file in googleFiles) {
        _availableBackups.add(BackupItem(
          name: file.name ?? 'Google Backup',
          path: file.id ?? '',
          isLocal: false,
          isGoogle: true,
          date: file.createdTime ?? DateTime.now(),
          size: int.tryParse(file.size ?? '0'),
        ));
      }
    } catch (e) {
       debugPrint('Error fetching Google Drive backups: $e');
    }
    
    _availableBackups.sort((a, b) => b.date.compareTo(a.date));
    
    _isLoading = false;
    notifyListeners();
  }

  Future<bool> restoreBackup(BackupItem item, RouterProvider routerProvider) async {
    _isLoading = true;
    notifyListeners();
    
    try {
      String jsonString;
      
      if (item.isLocal) {
        final file = File(item.path);
        jsonString = await file.readAsString();
      } else if (item.isGoogle) {
         final file = await _googleDrive.downloadFile(item.path, item.name);
         if (file == null) throw Exception('Google Drive download failed');
         jsonString = await file.readAsString();
      } else {
        if (!routerProvider.isConnected) throw Exception('Router not connected');
        final file = await routerProvider.downloadFile(item.name, item.name);
        if (file == null) throw Exception('Download failed');
        jsonString = await file.readAsString();
      }
      
      final Map<String, dynamic> data = jsonDecode(jsonString);
      final prefs = await SharedPreferences.getInstance();

      debugPrint('BackupProvider: Decoded JSON. Keys found: ${data.keys.toList()}');

      for (var entry in data.entries) {
        final key = entry.key;
        var value = entry.value;
        
        if (key == 'drug_catalog') {
           debugPrint('BackupProvider: Found drug_catalog! Type: ${value.runtimeType}');
           debugPrint('BackupProvider: drug_catalog value preview: ${value.toString().substring(0, value.toString().length > 100 ? 100 : value.toString().length)}...');
        }

        // Force encode known JSON blob keys if they appear as Objects/Lists
        // This handles cases where backup JSON was parsed as structured data instead of string
        final Set<String> jsonKeys = {
          'drug_catalog', 'patients_list', 'patient_queue', 
          'patient_queue_history', 'prescription_history',
          'ticket_design', 'patient_costs'
        };
        
        if (jsonKeys.contains(key) && (value is List || value is Map)) {
           debugPrint('BackupProvider: Converting complex key $key from ${value.runtimeType} back to JSON String');
           value = jsonEncode(value);
        }

        if (value is int) {
          await prefs.setInt(key, value);
        } else if (value is bool) {
          await prefs.setBool(key, value);
        } else if (value is double) {
          await prefs.setDouble(key, value);
        } else if (value is String) {
          debugPrint('Restoring String key: $key');
          await prefs.setString(key, value);
        } else if (value is List) {
           debugPrint('Restoring List key: $key');
           try {
             await prefs.setStringList(
               key, 
               (value as List).map((e) => e.toString()).toList()
             );
           } catch (e) {
             debugPrint('Error restoring list $key: $e');
           }
        }
      }
      
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('Restore Error: $e');
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }
}

class BackupItem {
  final String name;
  final String path;
  final bool isLocal;
  final bool isGoogle;
  final DateTime date;
  final int? size;

  BackupItem({
    required this.name,
    required this.path,
    required this.isLocal,
    this.isGoogle = false,
    required this.date,
    this.size,
  });
}
