import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'dart:io';
import 'dart:convert';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/foundation.dart';
import '../models/queue_item.dart';

class LocalDbService {
  static final LocalDbService _instance = LocalDbService._internal();
  factory LocalDbService() => _instance;
  LocalDbService._internal();

  Database? _database;

  /// The browser has no SQLite (sqflite has no web backend), so on web every method below keeps
  /// its rows in memory instead. On web the server is the source of truth and data is fetched
  /// again on every load, so this cache only needs to last for the open page.
  final _WebRows _web = _WebRows();

  static Map<String, dynamic> _row(Map<String, dynamic> json, {required Object? clinicId, required bool isSynced}) => {
        'id': json['id'],
        if (json['name'] != null) 'name': json['name'],
        if (json['type'] != null) 'type': json['type'],
        if (json['patientId'] != null) 'patientId': json['patientId'],
        'clinicId': clinicId,
        'jsonContent': jsonEncode(json),
        'lastUpdated': DateTime.now().toIso8601String(),
        'isSynced': isSynced ? 1 : 0,
      };

  /// Names of the pharmacy's form ('form') or drug ('drug') categories kept on this device.
  Future<List<String>> getPharmacyCategoryNames(String type) async {
    if (kIsWeb) {
      return _web.rows('pharmacy_categories').where((r) => r['type'] == type).map((r) => r['name'] as String).toList();
    }
    final db = await database;
    final rows = await db.query('pharmacy_categories', where: 'type = ?', whereArgs: [type]);
    return rows.map((e) => e['name'] as String).toList();
  }

  Future<Database> get database async {
    if (kIsWeb) throw UnsupportedError('No local SQLite database in the browser; use LocalDbService methods');
    if (_database != null) return _database!;
    _database = await _initDb();
    return _database!;
  }

  Future<Database> _initDb() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'queue_audio.db');

    return await openDatabase(
      path,
      version: 9, // Incremented version for the medical/oral condition catalog tables
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE audio_cache (
            id TEXT PRIMARY KEY,
            patientName TEXT,
            sequenceNumber INTEGER,
            base64Audio TEXT,
            filePath TEXT,
            timestamp TEXT
          )
        ''');
        // New patients table
        await db.execute('''
          CREATE TABLE patients (
            id TEXT PRIMARY KEY,
            name TEXT,
            clinicId TEXT,
            jsonContent TEXT,
            lastUpdated TEXT,
            isSynced INTEGER DEFAULT 0
          )
        ''');
        // X-Ray Requests table
        await db.execute('''
          CREATE TABLE xray_requests (
            id TEXT PRIMARY KEY,
            patientId TEXT,
            clinicId TEXT,
            jsonContent TEXT,
            lastUpdated TEXT,
            isSynced INTEGER DEFAULT 0
          )
        ''');
        // Lab Requests table
        await db.execute('''
          CREATE TABLE lab_requests (
            id TEXT PRIMARY KEY,
            patientId TEXT,
            clinicId TEXT,
            jsonContent TEXT,
            lastUpdated TEXT,
            isSynced INTEGER DEFAULT 0
          )
        ''');
        // Master Data Tables (V5)
        await db.execute('''
          CREATE TABLE xray_types (
            id TEXT PRIMARY KEY,
            clinicId TEXT,
            jsonContent TEXT,
            lastUpdated TEXT,
            isSynced INTEGER DEFAULT 0
          )
        ''');
        await db.execute('''
          CREATE TABLE lab_tests (
            id TEXT PRIMARY KEY,
            clinicId TEXT,
            jsonContent TEXT,
            lastUpdated TEXT,
            isSynced INTEGER DEFAULT 0
          )
        ''');
        await db.execute('''
          CREATE TABLE lab_groups (
            id TEXT PRIMARY KEY,
            clinicId TEXT,
            jsonContent TEXT,
            lastUpdated TEXT,
            isSynced INTEGER DEFAULT 0
          )
        ''');
        await db.execute('''
          CREATE TABLE services (
            id TEXT PRIMARY KEY,
            clinicId TEXT,
            jsonContent TEXT,
            lastUpdated TEXT,
            isSynced INTEGER DEFAULT 0
          )
        ''');
        await db.execute('''
          CREATE TABLE pharmacy_drugs (
            id TEXT PRIMARY KEY,
            clinicId TEXT,
            jsonContent TEXT,
            lastUpdated TEXT,
            isSynced INTEGER DEFAULT 0
          )
        ''');
        await db.execute('''
          CREATE TABLE pharmacy_suppliers (
            id TEXT PRIMARY KEY,
            clinicId TEXT,
            jsonContent TEXT,
            lastUpdated TEXT,
            isSynced INTEGER DEFAULT 0
          )
        ''');
        await db.execute('''
          CREATE TABLE pharmacy_categories (
            id TEXT PRIMARY KEY,
            type TEXT, -- 'form' or 'drug'
            name TEXT,
            isSynced INTEGER DEFAULT 0
          )
        ''');
        await db.execute('''
          CREATE TABLE pharmacy_boxes (
            id TEXT PRIMARY KEY,
            name TEXT,
            isSynced INTEGER DEFAULT 0
          )
        ''');
        // Generic cache (V8) — one shared table for any entity type instead of a bespoke
        // table per provider; see saveEntity/getEntities/etc. below.
        await db.execute('''
          CREATE TABLE entity_cache (
            entityType TEXT NOT NULL,
            id TEXT NOT NULL,
            clinicId TEXT,
            jsonContent TEXT,
            lastUpdated TEXT,
            isSynced INTEGER DEFAULT 0,
            PRIMARY KEY (entityType, id)
          )
        ''');
        // Condition catalogs (V9) — same shape as xray_types/lab_tests/services above: a
        // clinic's own rows plus shared 'global' ones (see getMasterData's OR clinicId).
        await db.execute('''
          CREATE TABLE medical_conditions (
            id TEXT PRIMARY KEY,
            clinicId TEXT,
            jsonContent TEXT,
            lastUpdated TEXT,
            isSynced INTEGER DEFAULT 0
          )
        ''');
        await db.execute('''
          CREATE TABLE oral_conditions (
            id TEXT PRIMARY KEY,
            clinicId TEXT,
            jsonContent TEXT,
            lastUpdated TEXT,
            isSynced INTEGER DEFAULT 0
          )
        ''');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          // Add filePath column for existing databases
          await db.execute('ALTER TABLE audio_cache ADD COLUMN filePath TEXT');
        }
        if (oldVersion < 3) {
          // Add patients table in version 3
          await db.execute('''
            CREATE TABLE patients (
              id TEXT PRIMARY KEY,
              name TEXT,
              jsonContent TEXT,
              lastUpdated TEXT,
              isSynced INTEGER DEFAULT 0
            )
          ''');
        }
        if (oldVersion < 4) {
          // Add clinical data tables in version 4
          await db.execute('''
            CREATE TABLE xray_requests (
              id TEXT PRIMARY KEY,
              patientId TEXT,
              clinicId TEXT,
              jsonContent TEXT,
              lastUpdated TEXT,
              isSynced INTEGER DEFAULT 0
            )
          ''');
          await db.execute('''
            CREATE TABLE lab_requests (
              id TEXT PRIMARY KEY,
              patientId TEXT,
              clinicId TEXT,
              jsonContent TEXT,
              lastUpdated TEXT,
              isSynced INTEGER DEFAULT 0
            )
          ''');
          await db.execute('''
            CREATE TABLE cost_entries (
              id TEXT PRIMARY KEY,
              patientId TEXT,
              clinicId TEXT,
              jsonContent TEXT,
              lastUpdated TEXT,
              isSynced INTEGER DEFAULT 0
            )
          ''');
        }
        if (oldVersion < 5) {
          // Version 5: Master Data synchronization tables
          await db.execute('''
            CREATE TABLE xray_types (
              id TEXT PRIMARY KEY,
              clinicId TEXT,
              jsonContent TEXT,
              lastUpdated TEXT,
              isSynced INTEGER DEFAULT 0
            )
          ''');
          await db.execute('''
            CREATE TABLE lab_tests (
              id TEXT PRIMARY KEY,
              clinicId TEXT,
              jsonContent TEXT,
              lastUpdated TEXT,
              isSynced INTEGER DEFAULT 0
            )
          ''');
          await db.execute('''
            CREATE TABLE lab_groups (
              id TEXT PRIMARY KEY,
              clinicId TEXT,
              jsonContent TEXT,
              lastUpdated TEXT,
              isSynced INTEGER DEFAULT 0
            )
          ''');
          await db.execute('''
            CREATE TABLE services (
              id TEXT PRIMARY KEY,
              clinicId TEXT,
              jsonContent TEXT,
              lastUpdated TEXT,
              isSynced INTEGER DEFAULT 0
            )
          ''');
        }
        if (oldVersion < 6) {
          // Version 6: Pharmacy Master Data
          await db.execute('''
            CREATE TABLE pharmacy_drugs (
              id TEXT PRIMARY KEY,
              clinicId TEXT,
              jsonContent TEXT,
              lastUpdated TEXT,
              isSynced INTEGER DEFAULT 0
            )
          ''');
          await db.execute('''
            CREATE TABLE pharmacy_suppliers (
              id TEXT PRIMARY KEY,
              clinicId TEXT,
              jsonContent TEXT,
              lastUpdated TEXT,
              isSynced INTEGER DEFAULT 0
            )
          ''');
          // Simplified categories and boxes as they are strings usually
          await db.execute('''
            CREATE TABLE pharmacy_categories (
              id TEXT PRIMARY KEY,
              type TEXT, -- 'form' or 'drug'
              name TEXT,
              isSynced INTEGER DEFAULT 0
            )
          ''');
          await db.execute('''
            CREATE TABLE pharmacy_boxes (
              id TEXT PRIMARY KEY,
              name TEXT,
              isSynced INTEGER DEFAULT 0
            )
          ''');
        }
        if (oldVersion < 7) {
          // Version 7: Add clinicId to patients table
          try {
            await db.execute('ALTER TABLE patients ADD COLUMN clinicId TEXT DEFAULT "main_clinic"');
          } catch (e) {
            debugPrint('LocalDb: Info - clinicId column might already exist in patients table: $e');
          }
        }
        if (oldVersion < 8) {
          // Version 8: generic entity cache, shared by any provider that doesn't have
          // (or doesn't need) its own bespoke table.
          await db.execute('''
            CREATE TABLE entity_cache (
              entityType TEXT NOT NULL,
              id TEXT NOT NULL,
              clinicId TEXT,
              jsonContent TEXT,
              lastUpdated TEXT,
              isSynced INTEGER DEFAULT 0,
              PRIMARY KEY (entityType, id)
            )
          ''');
        }
        if (oldVersion < 9) {
          // Version 9: medical/oral condition catalogs (global defaults + per-clinic additions).
          await db.execute('''
            CREATE TABLE medical_conditions (
              id TEXT PRIMARY KEY,
              clinicId TEXT,
              jsonContent TEXT,
              lastUpdated TEXT,
              isSynced INTEGER DEFAULT 0
            )
          ''');
          await db.execute('''
            CREATE TABLE oral_conditions (
              id TEXT PRIMARY KEY,
              clinicId TEXT,
              jsonContent TEXT,
              lastUpdated TEXT,
              isSynced INTEGER DEFAULT 0
            )
          ''');
        }
      },
    );
  }

  /// Get the directory for storing audio files
  Future<Directory> getAudioStorageDirectory() async {
    final appDir = await getApplicationDocumentsDirectory();
    final audioDir = Directory('${appDir.path}/queue_audio');
    if (!await audioDir.exists()) {
      await audioDir.create(recursive: true);
    }
    return audioDir;
  }

  // --- Audio Methods ---

  /// Save audio data and optionally save as WAV file to storage
  Future<void> saveAudio(QueueItem item, {bool saveToFile = true}) async {
    if (kIsWeb) {
      if (item.base64Audio == null) return;
      _web.put('audio_cache', item.id, {
        'id': item.id,
        'patientName': item.patientName,
        'sequenceNumber': item.sequenceNumber,
        'base64Audio': item.base64Audio,
        'filePath': null,
        'timestamp': item.timestamp.toIso8601String(),
      });
      return;
    }
    if (item.base64Audio == null) return;
    
    String? filePath;
    
    if (saveToFile) {
      try {
        // Save WAV file to storage
        final audioDir = await getAudioStorageDirectory();
        final fileName = 'audio_${item.id}.wav';
        final file = File('${audioDir.path}/$fileName');
        
        // Decode base64 and write to file
        final bytes = base64Decode(item.base64Audio!);
        await file.writeAsBytes(bytes);
        filePath = file.path;
        
        print('Audio file saved to: $filePath (${bytes.length} bytes)');
      } catch (e) {
        print('Error saving audio file: $e');
      }
    }
    
    final db = await database;
    await db.insert(
      'audio_cache',
      {
        'id': item.id,
        'patientName': item.patientName,
        'sequenceNumber': item.sequenceNumber,
        'base64Audio': item.base64Audio,
        'filePath': filePath,
        'timestamp': item.timestamp.toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Get audio data from database (returns base64)
  Future<String?> getAudio(String id) async {
    if (kIsWeb) return _web.get('audio_cache', id)?['base64Audio'] as String?;
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'audio_cache',
      where: 'id = ?',
      whereArgs: [id],
    );

    if (maps.isNotEmpty) {
      return maps.first['base64Audio'] as String?;
    }
    return null;
  }

  /// Get audio file path from database
  Future<String?> getAudioFilePath(String id) async {
    if (kIsWeb) return null;
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'audio_cache',
      where: 'id = ?',
      whereArgs: [id],
    );

    if (maps.isNotEmpty) {
      final filePath = maps.first['filePath'] as String?;
      if (filePath != null && await File(filePath).exists()) {
        return filePath;
      }
    }
    return null;
  }

  /// Clear cache older than specified hours (default 12 hours)
  Future<void> clearOldCache({int hours = 12}) async {
    if (kIsWeb) {
      final cutoff = DateTime.now().subtract(Duration(hours: hours)).toIso8601String();
      _web.removeWhere('audio_cache', (r) => (r['timestamp'] as String).compareTo(cutoff) < 0);
      return;
    }
    final db = await database;
    final cutoffTime = DateTime.now().subtract(Duration(hours: hours)).toIso8601String();
    
    // Get file paths before deleting from DB
    final List<Map<String, dynamic>> oldRecords = await db.query(
      'audio_cache',
      where: 'timestamp < ?',
      whereArgs: [cutoffTime],
    );
    
    // Delete associated files
    for (var record in oldRecords) {
      final filePath = record['filePath'] as String?;
      if (filePath != null) {
        try {
          final file = File(filePath);
          if (await file.exists()) {
            await file.delete();
            print('Deleted old audio file: $filePath');
          }
        } catch (e) {
          print('Error deleting file $filePath: $e');
        }
      }
    }
    
    // Delete database records
    final deletedCount = await db.delete(
      'audio_cache', 
      where: 'timestamp < ?', 
      whereArgs: [cutoffTime]
    );
    
    print('Cleared $deletedCount audio cache entries older than $hours hours');
  }

  /// Clean up orphaned files (files without database entries)
  Future<void> cleanupOrphanedFiles() async {
    if (kIsWeb) return;
    try {
      final audioDir = await getAudioStorageDirectory();
      final db = await database;
      
      // Get all file paths from database
      final List<Map<String, dynamic>> records = await db.query('audio_cache');
      final Set<String> dbFilePaths = records
          .map((r) => r['filePath'] as String?)
          .where((path) => path != null)
          .cast<String>()
          .toSet();
      
      // Check all files in directory
      final files = audioDir.listSync();
      for (var file in files) {
        if (file is File && !dbFilePaths.contains(file.path)) {
          await file.delete();
          print('Deleted orphaned audio file: ${file.path}');
        }
      }
    } catch (e) {
      print('Error cleaning up orphaned files: $e');
    }
  }

  // --- Patient Methods ---

  Future<void> savePatient(Map<String, dynamic> patientJson, {bool isSynced = false}) async {
    if (kIsWeb) return _web.put('patients', patientJson['id'], _row(patientJson, clinicId: patientJson['clinicId'] ?? 'main_clinic', isSynced: isSynced));
    final db = await database;
    await db.insert(
      'patients',
      {
        'id': patientJson['id'],
        'name': patientJson['name'],
        'clinicId': patientJson['clinicId'] ?? 'main_clinic',
        'jsonContent': jsonEncode(patientJson),
        'lastUpdated': DateTime.now().toIso8601String(),
        'isSynced': isSynced ? 1 : 0,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Map<String, dynamic>>> getPatients() async {
    if (kIsWeb) return _web.rows('patients').map((m) {
        final pt = jsonDecode(m['jsonContent'] as String) as Map<String, dynamic>;
        pt['isSynced'] = (m['isSynced'] as int) == 1;
        return pt;
      }).toList();
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query('patients');
    
    return maps.map((m) {
      // Decode the JSON content back to a map
      final pt = jsonDecode(m['jsonContent'] as String) as Map<String, dynamic>;
      // Ensure local sync status overrides the stored JSON one if needed, or rely on provider
      // But actually, we want to inject isSynced state from the DB column into the model
      pt['isSynced'] = (m['isSynced'] as int) == 1; 
      return pt;
    }).toList();
  }

  Future<void> deletePatient(String id) async {
    if (kIsWeb) return _web.remove('patients', id);
    final db = await database;
    await db.delete(
      'patients',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<bool> isTableEmpty(String table, {String? clinicId}) async {
    if (kIsWeb) return !_web.rows(table).any((r) => clinicId == null || r['clinicId'] == clinicId);
    final db = await database;
    List<Map<String, dynamic>> res;
    if (clinicId != null) {
      res = await db.query(table, where: 'clinicId = ?', whereArgs: [clinicId], limit: 1);
    } else {
      res = await db.query(table, limit: 1);
    }
    return res.isEmpty;
  }

  // --- Master Data Methods ---

  Future<void> saveMasterData(String table, Map<String, dynamic> json, {bool isSynced = false}) async {
    if (kIsWeb) return _web.put(table, json['id'], _row(json, clinicId: json['clinicId'] ?? 'global', isSynced: isSynced));
    final db = await database;
    await db.insert(
      table,
      {
        'id': json['id'],
        'clinicId': json['clinicId'] ?? 'global',
        'jsonContent': jsonEncode(json),
        'lastUpdated': DateTime.now().toIso8601String(),
        'isSynced': isSynced ? 1 : 0,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Map<String, dynamic>>> getMasterData(String table, String clinicId) async {
    if (kIsWeb) return _web.decoded(table, (r) => r['clinicId'] == clinicId || r['clinicId'] == 'global');
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      table,
      where: 'clinicId = ? OR clinicId = ?',
      whereArgs: [clinicId, 'global'],
    );
    return maps.map((m) => jsonDecode(m['jsonContent'] as String) as Map<String, dynamic>).toList();
  }

  Future<void> deleteMasterData(String table, String id) async {
    if (kIsWeb) return _web.remove(table, id);
    final db = await database;
    await db.delete(table, where: 'id = ?', whereArgs: [id]);
  }

  /// Ids of [table] rows (a clinic's own, or shared 'global' ones) still waiting to reach the
  /// server — the master-data counterpart of [getUnsyncedEntityIds].
  Future<Set<String>> getUnsyncedMasterDataIds(String table, String clinicId) async {
    if (kIsWeb) return _web.rows(table)
          .where((r) => (r['clinicId'] == clinicId || r['clinicId'] == 'global') && r['isSynced'] == 0)
          .map((r) => r['id'] as String)
          .toSet();
    final db = await database;
    final maps = await db.query(
      table,
      columns: ['id'],
      where: '(clinicId = ? OR clinicId = ?) AND isSynced = 0',
      whereArgs: [clinicId, 'global'],
    );
    return maps.map((m) => m['id'] as String).toSet();
  }

  Future<void> updateMasterDataSyncStatus(String table, String id, bool isSynced) async {
    if (kIsWeb) return _web.patch(table, id, isSynced);
    final db = await database;
    await db.update(
      table,
      {'isSynced': isSynced ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<bool> isMasterDataEmpty(String table, String clinicId) async {
    if (kIsWeb) return !_web.rows(table).any((r) => r['clinicId'] == clinicId || r['clinicId'] == 'global');
    final db = await database;
    final res = await db.query(
      table,
      where: 'clinicId = ? OR clinicId = ?',
      whereArgs: [clinicId, 'global'],
      limit: 1,
    );
    return res.isEmpty;
  }

  // Generic reconciliation for master data as well
  Future<void> reconcileMasterData(String table, String clinicId, List<String> currentCloudIds) async {
    if (kIsWeb) return _web.removeWhere(table, (r) => r['clinicId'] == clinicId && r['isSynced'] == 1 && !currentCloudIds.contains(r['id']));
    final db = await database;
    if (currentCloudIds.isEmpty) {
      await db.delete(
        table,
        where: 'clinicId = ? AND isSynced = 1',
        whereArgs: [clinicId],
      );
      return;
    }
    final String idList = currentCloudIds.map((id) => "'$id'").join(',');
    await db.delete(
      table,
      where: 'clinicId = ? AND isSynced = 1 AND id NOT IN ($idList)',
      whereArgs: [clinicId],
    );
  }

  Future<void> updatePatientSyncStatus(String id, bool isSynced) async {
    if (kIsWeb) return _web.patch('patients', id, isSynced);
    final db = await database;
    await db.update(
      'patients',
      {'isSynced': isSynced ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // --- Clinical Data Methods ---

  // X-Ray Requests
  Future<void> saveXRayRequest(Map<String, dynamic> json, {bool isSynced = false}) async {
    if (kIsWeb) return _web.put('xray_requests', json['id'], _row(json, clinicId: json['clinicId'], isSynced: isSynced));
    final db = await database;
    await db.insert(
      'xray_requests',
      {
        'id': json['id'],
        'patientId': json['patientId'],
        'clinicId': json['clinicId'],
        'jsonContent': jsonEncode(json),
        'lastUpdated': DateTime.now().toIso8601String(),
        'isSynced': isSynced ? 1 : 0,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Map<String, dynamic>>> getXRayRequests(String clinicId) async {
    if (kIsWeb) return _web.decoded('xray_requests', (r) => r['clinicId'] == clinicId);
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'xray_requests',
      where: 'clinicId = ?',
      whereArgs: [clinicId],
    );
    return maps.map((m) => jsonDecode(m['jsonContent'] as String) as Map<String, dynamic>).toList();
  }

  Future<void> deleteXRayRequest(String id) async {
    if (kIsWeb) return _web.remove('xray_requests', id);
    final db = await database;
    await db.delete('xray_requests', where: 'id = ?', whereArgs: [id]);
  }

  // Lab Requests
  Future<void> saveLabRequest(Map<String, dynamic> json, {bool isSynced = false}) async {
    if (kIsWeb) return _web.put('lab_requests', json['id'], _row(json, clinicId: json['clinicId'], isSynced: isSynced));
    final db = await database;
    await db.insert(
      'lab_requests',
      {
        'id': json['id'],
        'patientId': json['patientId'],
        'clinicId': json['clinicId'],
        'jsonContent': jsonEncode(json),
        'lastUpdated': DateTime.now().toIso8601String(),
        'isSynced': isSynced ? 1 : 0,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Map<String, dynamic>>> getLabRequests(String clinicId) async {
    if (kIsWeb) return _web.decoded('lab_requests', (r) => r['clinicId'] == clinicId);
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'lab_requests',
      where: 'clinicId = ?',
      whereArgs: [clinicId],
    );
    return maps.map((m) => jsonDecode(m['jsonContent'] as String) as Map<String, dynamic>).toList();
  }

  Future<void> deleteLabRequest(String id) async {
    if (kIsWeb) return _web.remove('lab_requests', id);
    final db = await database;
    await db.delete('lab_requests', where: 'id = ?', whereArgs: [id]);
  }

  // Cost Entries
  Future<void> saveCostEntry(Map<String, dynamic> json, {bool isSynced = false}) async {
    if (kIsWeb) return _web.put('cost_entries', json['id'], _row(json, clinicId: json['clinicId'], isSynced: isSynced));
    final db = await database;
    await db.insert(
      'cost_entries',
      {
        'id': json['id'],
        'patientId': json['patientId'],
        'clinicId': json['clinicId'],
        'jsonContent': jsonEncode(json),
        'lastUpdated': DateTime.now().toIso8601String(),
        'isSynced': isSynced ? 1 : 0,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Map<String, dynamic>>> getCostEntries(String clinicId) async {
    if (kIsWeb) return _web.decoded('cost_entries', (r) => r['clinicId'] == clinicId);
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'cost_entries',
      where: 'clinicId = ?',
      whereArgs: [clinicId],
    );
    return maps.map((m) => jsonDecode(m['jsonContent'] as String) as Map<String, dynamic>).toList();
  }

  Future<void> deleteCostEntry(String id) async {
    if (kIsWeb) return _web.remove('cost_entries', id);
    final db = await database;
    await db.delete('cost_entries', where: 'id = ?', whereArgs: [id]);
  }

  // Reconciliation: Remove local synced items that are no longer in the cloud
  Future<void> reconcileClinicalData(String table, String clinicId, List<String> currentCloudIds) async {
    if (kIsWeb) return _web.removeWhere(table, (r) => r['clinicId'] == clinicId && r['isSynced'] == 1 && !currentCloudIds.contains(r['id']));
    final db = await database;
    if (currentCloudIds.isEmpty) {
      // If cloud is empty, delete all synced items for this clinic
      await db.delete(
        table,
        where: 'clinicId = ? AND isSynced = 1',
        whereArgs: [clinicId],
      );
      return;
    }

    // Build the query to delete synced items NOT in the cloud list
    final String idList = currentCloudIds.map((id) => "'$id'").join(',');
    await db.delete(
      table,
      where: 'clinicId = ? AND isSynced = 1 AND id NOT IN ($idList)',
      whereArgs: [clinicId],
    );
  }

  // --- Generic Entity Cache (V8) ---
  //
  // A single shared table for any provider's local-first cache instead of a bespoke
  // `CREATE TABLE` + save/get/delete trio per data type (see patients/xray_requests/
  // cost_entries/etc. above for the older, per-entity version of this same pattern).
  // [entityType] is a short constant per provider (e.g. 'notes', 'todos').

  Future<void> saveEntity(String entityType, Map<String, dynamic> json, {bool isSynced = false}) async {
    if (kIsWeb) return _web.put('entity_cache', '$entityType|${json['id']}', {
          ..._row(json, clinicId: json['clinicId'] ?? 'main_clinic', isSynced: isSynced),
          'entityType': entityType,
        });
    final db = await database;
    await db.insert(
      'entity_cache',
      {
        'entityType': entityType,
        'id': json['id'],
        'clinicId': json['clinicId'] ?? 'main_clinic',
        'jsonContent': jsonEncode(json),
        'lastUpdated': DateTime.now().toIso8601String(),
        'isSynced': isSynced ? 1 : 0,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Map<String, dynamic>>> getEntities(String entityType, String clinicId) async {
    if (kIsWeb) return _web.decoded('entity_cache', (r) => r['entityType'] == entityType && r['clinicId'] == clinicId);
    final db = await database;
    final maps = await db.query(
      'entity_cache',
      where: 'entityType = ? AND clinicId = ?',
      whereArgs: [entityType, clinicId],
    );
    return maps.map((m) => jsonDecode(m['jsonContent'] as String) as Map<String, dynamic>).toList();
  }

  /// Ids of [entityType] rows still waiting to reach the server — the seed for a
  /// provider's in-memory pending-sync set at startup.
  Future<Set<String>> getUnsyncedEntityIds(String entityType, String clinicId) async {
    if (kIsWeb) return _web.rows('entity_cache')
          .where((r) => r['entityType'] == entityType && r['clinicId'] == clinicId && r['isSynced'] == 0)
          .map((r) => r['id'] as String)
          .toSet();
    final db = await database;
    final maps = await db.query(
      'entity_cache',
      columns: ['id'],
      where: 'entityType = ? AND clinicId = ? AND isSynced = 0',
      whereArgs: [entityType, clinicId],
    );
    return maps.map((m) => m['id'] as String).toSet();
  }

  Future<void> updateEntitySyncStatus(String entityType, String id, bool isSynced) async {
    if (kIsWeb) return _web.patch('entity_cache', '$entityType|$id', isSynced);
    final db = await database;
    await db.update(
      'entity_cache',
      {'isSynced': isSynced ? 1 : 0},
      where: 'entityType = ? AND id = ?',
      whereArgs: [entityType, id],
    );
  }

  Future<void> deleteEntity(String entityType, String id) async {
    if (kIsWeb) return _web.remove('entity_cache', '$entityType|$id');
    final db = await database;
    await db.delete('entity_cache', where: 'entityType = ? AND id = ?', whereArgs: [entityType, id]);
  }

  Future<bool> isEntityCacheEmpty(String entityType, String clinicId) async {
    if (kIsWeb) return !_web.rows('entity_cache').any((r) => r['entityType'] == entityType && r['clinicId'] == clinicId);
    final db = await database;
    final res = await db.query(
      'entity_cache',
      where: 'entityType = ? AND clinicId = ?',
      whereArgs: [entityType, clinicId],
      limit: 1,
    );
    return res.isEmpty;
  }
}

/// In-memory rows per table, used in the browser in place of SQLite.
class _WebRows {
  final Map<String, Map<String, Map<String, dynamic>>> _tables = {};

  Map<String, Map<String, dynamic>> _t(String table) => _tables.putIfAbsent(table, () => {});

  Future<void> put(String table, Object? key, Map<String, dynamic> row) async {
    _t(table)['$key'] = row;
  }

  Map<String, dynamic>? get(String table, String key) => _t(table)[key];

  Iterable<Map<String, dynamic>> rows(String table) => _t(table).values;

  List<Map<String, dynamic>> decoded(String table, bool Function(Map<String, dynamic>) test) =>
      rows(table).where(test).map((r) => jsonDecode(r['jsonContent'] as String) as Map<String, dynamic>).toList();

  Future<void> remove(String table, String key) async {
    _t(table).remove(key);
  }

  Future<void> removeWhere(String table, bool Function(Map<String, dynamic>) test) async {
    _t(table).removeWhere((_, r) => test(r));
  }

  Future<void> patch(String table, String key, bool isSynced) async {
    final r = _t(table)[key];
    if (r != null) r['isSynced'] = isSynced ? 1 : 0;
  }
}
