import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import '../services/mikrotik_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/mikrotik_interface.dart';
import '../models/mikrotik_file.dart';
import '../models/mikrotik_resource.dart';
import '../models/hotspot_user.dart';
import '../models/system_user.dart';
import '../models/mikrotik_disk.dart';
import 'package:azo_clinic/providers/permission_provider.dart';

class RouterProvider with ChangeNotifier {
  final MikrotikService _service = MikrotikService();
  
  bool _isLoading = false;
  String? _error;
  bool _isOfflineMode = false;
  
  static const String _keyHost = 'last_host';
  static const String _keyUser = 'last_user';
  static const String _keyPass = 'last_pass';
  
  List<MikrotikInterface> _interfaces = [];
  List<MikrotikFile> _files = [];
  List<HotspotUser> _hotspotUsers = [];
  List<MikrotikDisk> _disks = [];
  MikrotikResource? _resources;
  String? _deviceName;
  
  bool get isLoading => _isLoading;
  String? get error => _error;
  bool get isConnected => _service.isConnected;
  bool get isOfflineMode => _isOfflineMode;
  
  List<MikrotikInterface> get interfaces => _interfaces;
  List<MikrotikFile> get files => _files;
  List<HotspotUser> get hotspotUsers => _hotspotUsers;
  List<MikrotikDisk> get disks => _disks;
  MikrotikResource? get resources => _resources;
  String? get deviceName => _deviceName;

  Future<bool> login(String host, String user, String password, PermissionProvider permissionProvider) async {
    _isLoading = true;
    _error = null;
    _isOfflineMode = false;
    notifyListeners();
    
    // 1. Try online connection
    final success = await _service.connect(host: host, user: user, password: password);
    
    if (success) {
      await _saveCredentials(host, user, password);
      // Fetch remote users list immediately to verify permissions/passwords
      await permissionProvider.syncWithRemote(this);
      await refreshData(permissionProvider);
      _isOfflineMode = false;
    } else {
      // 2. Fallback to offline check
      final isOfflineValid = await _checkOfflineLogin(host, user, password);
      if (isOfflineValid) {
        _isOfflineMode = true;
        _error = 'MikroTik not found (Offline Mode)';
        return true; 
      } else {
        _error = _service.lastConnectionError ?? 'Failed to connect and no saved credentials match';
      }
    }
    
    _isLoading = false;
    notifyListeners();
    return success || _isOfflineMode;
  }

  /// Attempts to connect to the router without triggering full login UI state changes.
  /// Used for hybrid login where we might already be authenticated via Cloud.
  Future<bool> connectToRouter(String host, String user, String password) async {
    final success = await _service.connect(host: host, user: user, password: password);
    if (success) {
      await _saveCredentials(host, user, password);
      _isOfflineMode = false;
      notifyListeners();
      return true;
    }
    return false;
  }

  Future<void> _saveCredentials(String host, String user, String password) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyHost, host);
    await prefs.setString(_keyUser, user);
    await prefs.setString(_keyPass, password);
  }

  Future<bool> _checkOfflineLogin(String host, String user, String password) async {
    final prefs = await SharedPreferences.getInstance();
    final savedHost = prefs.getString(_keyHost);
    final savedUser = prefs.getString(_keyUser);
    final savedPass = prefs.getString(_keyPass);

    return host == savedHost && user == savedUser && password == savedPass;
  }

  Future<void> refreshData([PermissionProvider? permissionProvider]) async {
    if (_isOfflineMode) {
      _isLoading = false;
      notifyListeners();
      return;
    }
    if (!isConnected) return;
    
    _isLoading = true;
    notifyListeners();
    
    try {
      try {
        _interfaces = await _service.getInterfaces();
      } catch (e) {
        debugPrint('Error fetching interfaces: $e');
      }

      
      try {
        _disks = await _service.getDisks();
      } catch (e) {
        debugPrint('Error fetching disks: $e');
      }

      try {
        _files = await _service.getFiles();
      } catch (e) {
        debugPrint('Error fetching files: $e');
      }

      try {
        _resources = await _service.getResources();
      } catch (e) {
        debugPrint('Error fetching resources: $e');
      }

      try {
        _deviceName = await _service.getIdentity();
      } catch (e) {
        debugPrint('Error fetching identity: $e');
      }
      
      debugPrint('RefreshData complete: ${_interfaces.length} interfaces, ${_files.length} files, Device: $_deviceName');
      
      // Auto-sync staff permissions if connected
      if (permissionProvider != null) {
        await permissionProvider.syncWithRemote(this);
      }
    } catch (e) {
      debugPrint('RefreshData general error: $e');
      _error = e.toString();
    }
    
    _isLoading = false;
    notifyListeners();
  }

  Future<void> loadHotspotUsers() async {
    // Separate loading for hotspot users to avoid heavy init load
    _isLoading = true;
    notifyListeners();
    try {
      _hotspotUsers = await _service.getHotspotUsers();
    } catch (e) {
      debugPrint('Provider fetch error: $e');
    }
    _isLoading = false;
    notifyListeners();
  }

  Future<bool> addHotspotUser({
    required String name,
    required String password,
    String? profile,
    String? comment,
    String? server,
  }) async {
    final success = await _service.addHotspotUser(
      name: name,
      password: password,
      profile: profile,
      comment: comment,
      server: server,
    );
    if (success) await loadHotspotUsers();
    return success;
  }

  Future<bool> updateHotspotUser({
    required String id,
    String? name,
    String? password,
    String? profile,
    String? comment,
  }) async {
    final success = await _service.updateHotspotUser(
      id: id,
      name: name,
      password: password,
      profile: profile,
      comment: comment,
    );
    if (success) await loadHotspotUsers();
    return success;
  }

  Future<bool> deleteHotspotUser(String id) async {
    final success = await _service.deleteHotspotUser(id);
    if (success) await loadHotspotUsers();
    return success;
  }

  Future<void> toggleInterface(String id, bool currentlyDisabled) async {
    final success = await _service.toggleInterface(id, !currentlyDisabled);
    if (success) {
      await refreshData();
    }
  }

  Future<bool> uploadFile(File file) async {
    _isLoading = true;
    notifyListeners();
    
    final success = await _service.uploadFile(file);
    if (success) {
      await refreshData();
    } else {
      _error = 'Upload failed via both REST API and FTP. Please check router settings.';
    }
    
    _isLoading = false;
    notifyListeners();
    return success;
  }

  Future<bool> uploadFileToPath(File file, String remotePath) async {
    _isLoading = true;
    notifyListeners();
    
    final success = await _service.uploadFileToPath(file, remotePath);
    if (success) {
      await refreshData();
    } else {
      _error = 'Upload to $remotePath failed';
    }
    
    _isLoading = false;
    notifyListeners();
    return success;
  }

  Future<File?> downloadFile(String remoteFileName, String localFileName) async {
    _isLoading = true;
    notifyListeners();
    
    final appDir = await getTemporaryDirectory();
    final localPath = '${appDir.path}/$localFileName';
    
    final file = await _service.downloadFile(remoteFileName, localPath);
    
    _isLoading = false;
    notifyListeners();
    return file;
  }

  Future<void> deleteFile(String id) async {
    final success = await _service.deleteFile(id);
    if (success) {
      await refreshData();
    }
  }

  Future<bool> beep() async {
    return await _service.beep();
  }

  void logout() {
    _service.disconnect();
    _interfaces = [];
    _files = [];
    _hotspotUsers = [];
    _resources = null;
    _isOfflineMode = false;
    notifyListeners();
  }

  Future<List<MikrotikSystemUser>> getSystemUsers() async {
    return _service.getSystemUsers();
  }

  Future<bool> addSystemUser(String name, String password, String group) async {
    return _service.addSystemUser(name, password, group);
  }

  Future<bool> updateSystemUser(String id, {String? password, String? group}) async {
    return _service.updateSystemUser(id, password: password, group: group);
  }

  Future<bool> deleteSystemUser(String id) async {
    return _service.deleteSystemUser(id);
  }
}
