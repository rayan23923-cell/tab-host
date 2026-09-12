import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../services/firestore_service.dart';
import '../models/clinic_user.dart';
import '../providers/permission_provider.dart';

class DebugPermissionsScreen extends StatefulWidget {
  const DebugPermissionsScreen({super.key});

  @override
  State<DebugPermissionsScreen> createState() => _DebugPermissionsScreenState();
}

class _DebugPermissionsScreenState extends State<DebugPermissionsScreen> {
  String _logs = '';
  final _firestore = FirebaseFirestore.instance;
  final _auth = FirebaseAuth.instance;

  void _log(String message) {
    setState(() {
      _logs += '${DateTime.now().toIso8601String().split('T')[1].substring(0, 8)}: $message\n';
    });
    debugPrint('DebugPermissions: $message');
  }

  Future<void> _checkAuth() async {
    final user = _auth.currentUser;
    _log('Auth User: ${user?.uid}');
    _log('Email: ${user?.email}');
    if (user != null) {
      final token = await user.getIdTokenResult();
      _log('Claims: ${token.claims}');
    }
  }

  Future<void> _checkProfile() async {
    final user = _auth.currentUser;
    if (user == null) return;
    
    _log('Reading profile for ${user.uid}...');
    try {
      final doc = await _firestore.collection('users').doc(user.uid).get();
      if (doc.exists) {
        _log('Profile FOUND.');
        final data = doc.data()!;
        _log('Role: ${data['defaultRole']} (0=Admin, 1=Doctor, etc)');
        _log('ClinicId: ${data['clinicId']}');
        _log('Permissions: ${data['permissions']}');
      } else {
        _log('Profile NOT FOUND.');
      }
    } catch (e) {
      _log('Error reading profile: $e');
    }
  }

  Future<void> _tryWritePatient() async {
    final user = _auth.currentUser;
    if (user == null) return;
    
    _log('Attempting write to patients...');
    final testId = 'test_${DateTime.now().millisecondsSinceEpoch}';
    try {
      await _firestore.collection('patients').doc(testId).set({
        'name': 'Test Patient',
        'clinicId': 'main_clinic', // Assuming this is what we want
        'createdById': user.uid,
        'createdAt': FieldValue.serverTimestamp(),
      });
      _log('Write SUCCESS!');
      await _firestore.collection('patients').doc(testId).delete();
    } catch (e) {
      _log('Write FAILED: $e');
    }
  }

  Future<void> _tryForceCreateProfile() async {
     final user = _auth.currentUser;
     if (user == null) return;
     _log('Forcing profile creation...');
     try {
       final newUser = ClinicUser(
          id: user.uid,
          username: user.email?.split('@')[0] ?? 'user',
          email: user.email ?? '',
          password: '', // Not needed for profile
          defaultRole: UserRole.doctor, // Guessing
          permissions: [],
          clinicId: 'main_clinic',
       );
       await FirestoreService().saveUserProfile(newUser);
       _log('Profile Creation SUCCESS');
     } catch (e) {
       _log('Profile Creation FAILED: $e');
     }
  }

  Future<void> _repairSpecificUser() async {
    final currentUser = _auth.currentUser;
    // We expect the ADMIN to run this
    _log('Current User (Admin?): ${currentUser?.email}');
    
    const targetUid = 'Zf87dln5nRhkAge2GCOtKguKnu93'; // UID from logs
    const targetEmail = 'd@d.com';
    
    try {
       final newUser = ClinicUser(
          id: targetUid,
          username: 'dr_d',
          email: targetEmail,
          password: '', 
          defaultRole: UserRole.doctor, 
          permissions: ['patients_view', 'patients_create', 'patients_edit'], // Basic permissions
          clinicId: 'main_clinic',
       );
       await FirestoreService().saveUserProfile(newUser);
       _log('Repair SUCCESS! Profile created for $targetEmail');
    } catch (e) {
       _log('Repair FAILED: $e');
    }
  }

  Future<void> _repairAdminSelf() async {
    final user = _auth.currentUser;
    if (user == null) return;
    _log('Attempting Admin Self-Repair (Force Admin Role)...');
    try {
       final adminUser = ClinicUser(
          id: user.uid,
          username: 'admin',
          email: user.email ?? 'admin@clinic.com',
          password: '',
          defaultRole: UserRole.admin,
          permissions: PermissionProvider.allFeatures,
          clinicId: 'main_clinic',
          isSuperAdmin: true,
       );
       await FirestoreService().saveUserProfile(adminUser);
       _log('Admin Self-Repair SUCCESS');
    } catch (e) {
       _log('Admin Self-Repair FAILED: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Debug Permissions')),
      body: Column(
        children: [
          Wrap(
            spacing: 8,
            children: [
              ElevatedButton(onPressed: _checkAuth, child: const Text('Check Auth')),
              ElevatedButton(onPressed: _checkProfile, child: const Text('Read Profile')),
              ElevatedButton(onPressed: _tryWritePatient, child: const Text('Write Patient')),
              ElevatedButton(onPressed: _tryForceCreateProfile, child: const Text('Force Profile')),
               ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
                onPressed: _repairSpecificUser, 
                child: const Text('ADMIN: Repair d@d.com')
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.orange, foregroundColor: Colors.white),
                onPressed: _repairAdminSelf, 
                child: const Text('Repair MYSELF (Admin)')
              ),
              ElevatedButton(onPressed: () => setState(() => _logs = ''), child: const Text('Clear')),
            ],
          ),
          Expanded(
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.all(8.0),
                child: Text(_logs, style: const TextStyle(fontFamily: 'Courier', fontSize: 12)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
