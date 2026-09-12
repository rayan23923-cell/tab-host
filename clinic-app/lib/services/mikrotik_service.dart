import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:router_os_client/router_os_client.dart';
import 'package:http/http.dart' as http;
import 'package:ftpconnect/ftpconnect.dart';
import '../models/mikrotik_interface.dart';
import '../models/mikrotik_file.dart';
import '../models/mikrotik_resource.dart';
import '../models/hotspot_user.dart';
import '../models/system_user.dart';
import '../models/mikrotik_disk.dart';

class MikrotikService {
  RouterOSClient? _client;
  String? _host;
  String? _user;
  String? _password;
  bool _isConnected = false;
  String? _lastConnectionError;

  bool get isConnected => _isConnected;
  String? get lastConnectionError => _lastConnectionError;

  Future<bool> connect({
    required String host,
    required String user,
    required String password,
    int port = 8728,
    bool useSsl = false,
  }) async {
    _lastConnectionError = null;
    try {
      _host = host;
      _user = user;
      _password = password;

      _client = RouterOSClient(
        address: host,
        user: user,
        password: password,
        port: port,
        useSsl: useSsl,
        verbose: kDebugMode,
      );

      await _client!.login().timeout(const Duration(seconds: 10));
      _isConnected = true;
      
      // Auto-detect storage root after connection
      await _detectStorageRoot();
      
      return true;
    } catch (e) {
      _isConnected = false;
      _lastConnectionError = e.toString();
      debugPrint('Connection error: $e');
      return false;
    }
  }

  String _storageRoot = ''; // Dynamically detected storage root

  Future<void> _detectStorageRoot() async {
    debugPrint('Starting Storage Probe...');
    _storageRoot = ''; // Default to root
    
    // Candidates to check - USB first as requested by user
    List<String> candidates = [];
    
    try {
      // Get available storage locations
      final files = await getFiles();
      final disks = await getDisks();
      
      // Priority order: usb1 -> flash -> root
      // Check for usb1 first
      if (disks.any((d) => d.slot == 'usb1')) {
        candidates.add('usb1');
      }
      
      // Then flash
      if (files.any((f) => f.name == 'flash' && f.type == 'directory')) {
        candidates.add('flash');
      }
      
      // Add other disks
      for (var d in disks) {
        if (!candidates.contains(d.slot)) candidates.add(d.slot);
      }
      
      // Root as last resort
      candidates.add('');

      debugPrint('Storage candidates to probe: $candidates');

      for (String root in candidates) {
        final probeDir = root.isEmpty ? 'clinic_probe' : '$root/clinic_probe';
        debugPrint('Probing write access on: "$root" (trying to create $probeDir)...');
        
        bool success = await createDirectory(probeDir);
        
        if (success) {
          debugPrint('SUCCESS: Writable storage found at "$root"');
          _storageRoot = root;
          
          // Cleanup probe dir (fire and forget)
           _deleteProbeDir(probeDir);
          
          return;
        } else {
          debugPrint('FAILURE: Could not create directory on "$root"');
        }
      }
      
      debugPrint('WARNING: No writable storage found among candidates. Defaulting to root.');
      _storageRoot = ''; 
      
    } catch (e) {
      debugPrint('Error during storage probe: $e');
    }
  }

  Future<void> _deleteProbeDir(String path) async {
      try {
           final url = Uri.parse('http://$_host/rest/file/$path');
           await http.delete(
            url,
            headers: {'Authorization': 'Basic ${base64Encode(utf8.encode('$_user:$_password'))}',}
           );
      } catch (_) {}
  }

  void disconnect() {
    _client?.close();
    _isConnected = false;
  }

  Future<List<MikrotikInterface>> getInterfaces() async {
    if (!_isConnected) return [];
    final response = await _client!.talk(['/interface/print']).timeout(const Duration(seconds: 15));
    return response.map((e) => MikrotikInterface.fromMap(e)).toList();
  }

  Future<List<MikrotikFile>> getFiles() async {
    if (!_isConnected) return [];
    try {
      // Use .proplist to ensure we get the fields we need and reduce data transfer
      final response = await _client!.talk([
        '/file/print',
        '=.proplist=.id,name,type,size,creation-time'
      ]).timeout(const Duration(seconds: 10));
      
      debugPrint('Raw file response count: ${response.length}');
      if (response.isNotEmpty) {
        debugPrint('First file raw data: ${response.first}');
      }
      return response.map((e) => MikrotikFile.fromMap(e)).toList();
    } catch (e) {
      debugPrint('Error getting files: $e');
      return [];
    }
  }

  Future<MikrotikResource?> getResources() async {
    if (!_isConnected) return null;
    try {
      // Try without .proplist first (more compatible)
      final response = await _client!.talk(['/system/resource/print']).timeout(const Duration(seconds: 30));
      
      debugPrint('Raw resource response count: ${response.length}');
      if (response.isNotEmpty) {
        debugPrint('Raw resource data: ${response.first}');
        return MikrotikResource.fromMap(response.first);
      } else {
        debugPrint('Resource response was empty');
      }
    } catch (e) {
      debugPrint('Error getting resources: $e');
    }
    return null;
  }

  Future<List<MikrotikDisk>> getDisks() async {
    if (!_isConnected) return [];
    try {
      final response = await _client!.talk(['/disk/print']).timeout(const Duration(seconds: 10));
      return response.map((e) => MikrotikDisk.fromMap(e)).toList();
    } catch (e) {
      debugPrint('Error getting disks: $e');
      return [];
    }
  }

  Future<bool> toggleInterface(String id, bool disabled) async {
    if (!_isConnected) return false;
    final cmd = disabled ? '/interface/disable' : '/interface/enable';
    try {
      await _client!.talk([cmd, '=.id=$id']);
      return true;
    } catch (e) {
      return false;
    }
  }

  /// Upload file using REST API (v7+) or FTP fallback
  Future<bool> uploadFile(File file) async {
    if (_host == null || _user == null || _password == null) return false;
    
    // 1. Try REST API upload first
    final restSuccess = await _uploadFileRest(file);
    if (restSuccess) return true;
    
    // 2. Fallback to FTP
    debugPrint('REST upload failed, falling back to FTP...');
    return await _uploadFileFtp(file);
  }

  /// Upload file using REST API (v7+)
  Future<bool> _uploadFileRest(File file) async {
    final fileName = file.path.split(Platform.pathSeparator).last;
    final url = Uri.parse('http://$_host/rest/file/$fileName');
    
    try {
      debugPrint('Attempting REST upload: $fileName to $url');
      final bytes = await file.readAsBytes();
      
      final response = await http.put(
        url,
        headers: {
          'Authorization': 'Basic ${base64Encode(utf8.encode('$_user:$_password'))}',
          'Content-Type': 'application/octet-stream',
        },
        body: bytes,
      ).timeout(const Duration(seconds: 30)); 
      
      debugPrint('REST Upload response: ${response.statusCode}');
      
      if (response.statusCode == 200 || response.statusCode == 201) {
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('REST Upload error: $e');
      return false;
    }
  }

  /// Upload file using FTP
  Future<bool> _uploadFileFtp(File file) async {
    final ftpClient = FTPConnect(_host!, user: _user!, pass: _password!);
    try {
      debugPrint('Connecting to FTP...');
      await ftpClient.connect();
      debugPrint('Connected to FTP. Uploading...');
      await ftpClient.uploadFile(file);
      await ftpClient.disconnect();
      debugPrint('FTP Upload successful');
      return true;
    } catch (e) {
      debugPrint('FTP Upload error: $e');
      try {
        await ftpClient.disconnect();
      } catch (_) {}
      return false;
    }
  }

  /// Download file using REST API (v7+) or FTP fallback
  Future<File?> downloadFile(String remoteFileName, String localPath) async {
    if (_host == null || _user == null || _password == null) return null;
    
    // Ensure the path starts with storage root if not already present
    final finalPath = _ensurePathPrefix(remoteFileName);
    debugPrint('Downloading file from path: $finalPath (original: $remoteFileName, storage root: "$_storageRoot")');
    
    // Use FTP for download since REST API doesn't work reliably on this router
    debugPrint('Using FTP download for: $finalPath');
    return await _downloadFileFtp(finalPath, localPath);
  }

  /// Download file using REST API (v7+)
  Future<File?> _downloadFileRest(String remoteFileName, String localPath) async {
    final url = Uri.parse('http://$_host/rest/file/$remoteFileName');
    
    try {
      debugPrint('Attempting REST download: $remoteFileName from $url');
      final response = await http.get(
        url,
        headers: {
          'Authorization': 'Basic ${base64Encode(utf8.encode('$_user:$_password'))}',
        },
      ).timeout(const Duration(seconds: 30)); 
      
      debugPrint('REST Download response: ${response.statusCode}');
      
      if (response.statusCode == 200) {
        final file = File(localPath);
        await file.writeAsBytes(response.bodyBytes);
        return file;
      }
      return null;
    } catch (e) {
      debugPrint('REST Download error: $e');
      return null;
    }
  }

  /// Download file using FTP
  Future<File?> _downloadFileFtp(String remoteFileName, String localPath) async {
    final ftpClient = FTPConnect(_host!, user: _user!, pass: _password!);
    try {
      // Ensure parent directory exists
      final file = File(localPath);
      final parentDir = file.parent;
      if (!await parentDir.exists()) {
        await parentDir.create(recursive: true);
      }
      
      debugPrint('Connecting to FTP...');
      await ftpClient.connect();
      debugPrint('Connected to FTP. Downloading $remoteFileName...');
      await ftpClient.downloadFile(remoteFileName, file);
      await ftpClient.disconnect();
      debugPrint('FTP Download successful');
      return file;
    } catch (e) {
      debugPrint('FTP Download error: $e');
      try {
        await ftpClient.disconnect();
      } catch (_) {}
      return null;
    }
  }

  /// Delete a file
  Future<bool> deleteFile(String id) async {
    if (!_isConnected) return false;
    try {
      await _client!.talk(['/file/remove', '=.id=$id']).timeout(const Duration(seconds: 10));
      return true;
    } catch (e) {
      return false;
    }
  }

  /// Get router identity (device name)
  Future<String?> getIdentity() async {
    if (!_isConnected) return null;
    try {
      final response = await _client!.talk(['/system/identity/print']).timeout(const Duration(seconds: 30));
      if (response.isNotEmpty) {
        return response.first['name'];
      }
    } catch (e) {
      debugPrint('Error getting identity: $e');
    }
    return null;
  }

  Future<List<HotspotUser>> getHotspotUsers() async {
    if (!_isConnected) return [];
    try {
      final response = await _client!.talk(['/ip/hotspot/user/print']).timeout(const Duration(seconds: 20));
      return response.map((e) => HotspotUser.fromMap(e)).toList();
    } catch (e) {
      debugPrint('Error fetching hotspot users: $e');
      return [];
    }
  }

  Future<bool> addHotspotUser({
    required String name,
    required String password,
    String? profile,
    String? comment,
    String? server,
  }) async {
    if (!_isConnected) return false;
    try {
      final List<String> cmd = ['/ip/hotspot/user/add', '=name=$name', '=password=$password'];
      if (profile != null) cmd.add('=profile=$profile');
      if (comment != null) cmd.add('=comment=$comment');
      if (server != null) cmd.add('=server=$server');
      
      await _client!.talk(cmd);
      return true;
    } catch (e) {
      debugPrint('Error adding hotspot user: $e');
      return false;
    }
  }

  Future<bool> updateHotspotUser({
    required String id,
    String? name,
    String? password,
    String? profile,
    String? comment,
  }) async {
    if (!_isConnected) return false;
    try {
      final List<String> cmd = ['/ip/hotspot/user/set', '=.id=$id'];
      if (name != null) cmd.add('=name=$name');
      if (password != null) cmd.add('=password=$password');
      if (profile != null) cmd.add('=profile=$profile');
      if (comment != null) cmd.add('=comment=$comment');
      
      await _client!.talk(cmd);
      return true;
    } catch (e) {
      debugPrint('Error updating hotspot user: $e');
      return false;
    }
  }

  Future<bool> deleteHotspotUser(String id) async {
    if (!_isConnected) return false;
    try {
      await _client!.talk(['/ip/hotspot/user/remove', '=.id=$id']);
      return true;
    } catch (e) {
      debugPrint('Error deleting hotspot user: $e');
      return false;
    }
  }

  Future<bool> beep() async {
// ... existing beep ...
    if (!_isConnected) return false;
    try {
      // Try root beep command
      await _client!.talk(['/beep', '=length=0.1s', '=frequency=2000']).timeout(const Duration(seconds: 5));
      return true;
    } catch (e) {
      debugPrint('Error beeping: $e');
      return false;
    }
  }

  Future<List<MikrotikSystemUser>> getSystemUsers() async {
    if (!_isConnected) return [];
    try {
      final response = await _client!.talk(['/user/print']).timeout(const Duration(seconds: 10));
      return response.map((e) => MikrotikSystemUser.fromMap(e)).toList();
    } catch (e) {
      debugPrint('Error getting system users: $e');
      return [];
    }
  }

  Future<bool> addSystemUser(String name, String password, String group) async {
    if (!_isConnected) return false;
    try {
      await _client!.talk([
        '/user/add',
        '=name=$name',
        '=password=$password',
        '=group=$group'
      ]);
      return true;
    } catch (e) {
      debugPrint('Error adding system user: $e');
      return false;
    }
  }

  Future<bool> updateSystemUser(String id, {String? password, String? group}) async {
    if (!_isConnected) return false;
    try {
      final List<String> cmd = ['/user/set', '=.id=$id'];
      if (password != null && password.isNotEmpty) cmd.add('=password=$password');
      if (group != null) cmd.add('=group=$group');
      
      await _client!.talk(cmd);
      return true;
    } catch (e) {
      debugPrint('Error updating system user: $e');
      return false;
    }
  }

  Future<bool> deleteSystemUser(String id) async {
    if (!_isConnected) return false;
    try {
      await _client!.talk(['/user/remove', '=.id=$id']);
      return true;
    } catch (e) {
      debugPrint('Error deleting system user: $e');
      return false;
    }
  }

  /// Create a directory on the MikroTik disk
  Future<bool> createDirectory(String path) async {
    if (!_isConnected) return false;
    try {
      debugPrint('Creating directory: $path using RouterOS API');
      
      // MikroTik RouterOS doesn't support creating directories via REST API POST
      // We need to use the RouterOS API command instead
      await _client!.talk([
        '/file/add',
        '=name=$path',
        '=type=directory'
      ]).timeout(const Duration(seconds: 10));
      
      debugPrint('Create directory "$path" SUCCESS');
      return true;
    } catch (e) {
      // Directory might already exist, which is fine - return true
      if (e.toString().contains('already exists')) {
        debugPrint('Directory "$path" already exists - OK');
        return true;
      }
      debugPrint('Error creating directory "$path": $e');
      return false;
    }
  }

  /// Ensure valid directory hierarchy exists
  Set<String> _createdDirectories = {}; // Cache of directories we've already created
  
  Future<void> ensureDirectoryHierarchy(String fullPath) async {
    List<String> parts = fullPath.split('/');
    if (parts.isEmpty) return;
    
    String currentPath = '';
    
    // Iterate through all parts except the last one (filename)
    for (int i = 0; i < parts.length - 1; i++) {
      if (currentPath.isNotEmpty) {
        currentPath += '/${parts[i]}';
      } else {
        currentPath = parts[i];
      }
      
      // Skip if we've already created this directory in this session
      if (_createdDirectories.contains(currentPath)) {
        continue;
      }
      
      // Try to create this directory level
      try {
        bool success = await createDirectory(currentPath);
        if (success) {
          _createdDirectories.add(currentPath);
        }
      } catch (_) {}
    }
  }

  /// Upload file to a specific remote path
  Future<bool> uploadFileToPath(File file, String remotePath) async {
    if (_host == null || _user == null || _password == null) return false;
    
    final String finalPath = _ensurePathPrefix(remotePath);
    debugPrint('Uploading file to path: $finalPath (original: $remotePath, storage root: "$_storageRoot")');
    
    // First, ensure directory hierarchy exists
    await ensureDirectoryHierarchy(finalPath);
    
    // Use FTP for upload since REST API returns 415 on this router
    debugPrint('Using FTP upload for: $finalPath');
    return await _uploadFileFtpToPath(file, finalPath);
  }

  Future<bool> _uploadFileFtpToPath(File file, String remotePath) async {
    final ftpClient = FTPConnect(_host!, user: _user!, pass: _password!);
    try {
      await ftpClient.connect();
      // Try to create directory via FTP if possible? 
      // FTPConnect library's uploadFile might not create dirs recursively.
      // But we already tried via REST.
      await ftpClient.uploadFile(file, sRemoteName: remotePath);
      await ftpClient.disconnect();
      return true;
    } catch (e) {
      debugPrint('FTP Upload to path error: $e');
      try { await ftpClient.disconnect(); } catch (_) {}
      return false;
    }
  }
  String _ensurePathPrefix(String remotePath) {
    debugPrint('_ensurePathPrefix: input="$remotePath", storageRoot="$_storageRoot"');
    
    if (remotePath.contains('/')) {
         final firstPart = remotePath.split('/').first;
         if (firstPart == 'flash' || firstPart == 'disk' || firstPart.startsWith('usb') || firstPart.startsWith('disk')) {
           debugPrint('_ensurePathPrefix: path already has prefix, returning: $remotePath');
           return remotePath;
         }
    }
    
    if (_storageRoot.isEmpty) {
      debugPrint('_ensurePathPrefix: storage root is empty, returning: $remotePath');
      return remotePath;
    }
    
    final result = '$_storageRoot/$remotePath';
    debugPrint('_ensurePathPrefix: adding prefix, returning: $result');
    return result;
  }

  // --- Cloud DDNS ---
  Future<String?> getCloudDnsName() async {
    if (!_isConnected) return null;
    try {
      final response = await _client!.talk(['/ip/cloud/print']).timeout(const Duration(seconds: 10));
      if (response.isNotEmpty) {
        return response.first['dns-name'];
      }
    } catch (e) {
      debugPrint('Error getting Cloud DNS: $e');
    }
    return null;
  }
  
  Future<String?> getPublicIp() async {
      if (!_isConnected) return null;
      try {
        final response = await _client!.talk(['/ip/cloud/print']).timeout(const Duration(seconds: 10));
        if (response.isNotEmpty) {
          return response.first['public-address'];
        }
      } catch (e) {
        debugPrint('Error getting Public IP: $e');
      }
      return null;
    }

  Future<bool> enableCloudDns() async {
    if (!_isConnected) return false;
    try {
      await _client!.talk(['/ip/cloud/set', '=ddns-enabled=yes']);
      return true;
    } catch (e) {
      debugPrint('Error enabling Cloud DNS: $e');
      return false;
    }
  }

  // --- IP & Firewall ---
  
  Future<bool> assignIpAddress(String address, String interface) async {
      if (!_isConnected) return false;
      try {
           await _client!.talk([
             '/ip/address/add',
             '=address=$address',
             '=interface=$interface'
           ]);
           return true; 
      } catch (e) {
          // If already exists, we consider it success or we can check error message
           debugPrint('Error assigning IP (might exist): $e');
           return false;
      }
  }

  Future<bool> addFirewallNatRule({
    required String srcAddress,
    String comment = 'NAT',
  }) async {
    if (!_isConnected) return false;
    try {
      await _client!.talk([
        '/ip/firewall/nat/add',
        '=chain=srcnat',
        '=src-address=$srcAddress',
        '=action=masquerade',
        '=comment=$comment',
      ]);
      return true;
    } catch (e) {
      debugPrint('Error adding NAT rule: $e');
      return false;
    }
  }
}
