import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/clinic.dart';
import '../services/firebase_sync_service.dart';

class ClinicManagementProvider with ChangeNotifier {
  List<Clinic> _clinics = [];
  bool _isLoading = false;

  List<Clinic> get clinics => _clinics;
  bool get isLoading => _isLoading;

  final FirebaseSyncService _firebaseSync = FirebaseSyncService();

  ClinicManagementProvider() {
    _loadClinics();
  }

  Future<void> _loadClinics() async {
    final prefs = await SharedPreferences.getInstance();
    final clinicsJson = prefs.getString('clinics');
    
    if (clinicsJson != null) {
      final List<dynamic> decoded = jsonDecode(clinicsJson);
      _clinics = decoded.map((c) => Clinic.fromMap(c)).toList();
    } else {
      // Create default "Main Clinic" for existing data
      _clinics = [
        Clinic.create(
          name: 'Main Clinic',
          adminEmail: 'admin@mikrotik.clinic',
          adminPassword: 'admin123', // Should be hashed in production
        ),
      ];
      await _saveClinics();
    }
    
    notifyListeners();
  }

  Future<void> _saveClinics() async {
    final prefs = await SharedPreferences.getInstance();
    final clinicsJson = jsonEncode(_clinics.map((c) => c.toMap()).toList());
    await prefs.setString('clinics', clinicsJson);
  }

  Future<void> createClinic(Clinic clinic) async {
    _clinics.add(clinic);
    await _saveClinics();
    _firebaseSync.syncData('clinics', clinic.id, clinic.toMap());
    notifyListeners();
  }

  Future<void> updateClinic(String id, Clinic clinic) async {
    final index = _clinics.indexWhere((c) => c.id == id);
    if (index != -1) {
      _clinics[index] = clinic;
      await _saveClinics();
      _firebaseSync.syncData('clinics', id, clinic.toMap());
      notifyListeners();
    }
  }

  Future<void> activateClinic(String id) async {
    final index = _clinics.indexWhere((c) => c.id == id);
    if (index != -1) {
      _clinics[index] = _clinics[index].copyWith(isActive: true);
      await _saveClinics();
      _firebaseSync.syncData('clinics', id, _clinics[index].toMap());
      notifyListeners();
    }
  }

  Future<void> deactivateClinic(String id) async {
    final index = _clinics.indexWhere((c) => c.id == id);
    if (index != -1) {
      _clinics[index] = _clinics[index].copyWith(isActive: false);
      await _saveClinics();
      _firebaseSync.syncData('clinics', id, _clinics[index].toMap());
      notifyListeners();
    }
  }

  Future<void> deleteClinic(String id) async {
    _clinics.removeWhere((c) => c.id == id);
    await _saveClinics();
    _firebaseSync.deleteData('clinics', id);
    notifyListeners();
  }

  Clinic? getClinicById(String id) {
    try {
      return _clinics.firstWhere((c) => c.id == id);
    } catch (e) {
      return null;
    }
  }

  Future<String> syncWithCloud() async {
    _isLoading = true;
    notifyListeners();
    
    try {
      final cloudData = await _firebaseSync.fetchCollection('clinics');
      if (cloudData == null) {
        debugPrint('ClinicManagementProvider: Cloud fetch failed, skipping sync.');
        _isLoading = false;
        notifyListeners();
        return 'Sync Error: Connection/Permission Failure';
      }
      final Set<String> cloudIds = {};
      
      for (var item in cloudData) {
        final cloudClinic = Clinic.fromMap(item);
        cloudIds.add(cloudClinic.id);
        
        final index = _clinics.indexWhere((c) => c.id == cloudClinic.id);
        if (index == -1) {
          _clinics.add(cloudClinic);
        } else {
          _clinics[index] = cloudClinic;
        }
      }
      
      await _saveClinics();
      
      for (var clinic in _clinics) {
        if (!cloudIds.contains(clinic.id)) {
          await _firebaseSync.syncData('clinics', clinic.id, clinic.toMap());
        }
      }
      
      _isLoading = false;
      notifyListeners();
      return 'Clinics synced successfully';
    } catch (e) {
      _isLoading = false;
      notifyListeners();
      return 'Sync error: $e';
    }
  }
}
