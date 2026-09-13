import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import '../models/clinic_user.dart';
import '../providers/permission_provider.dart';

class FirestoreService {
  static final FirestoreService _instance = FirestoreService._internal();
  factory FirestoreService() => _instance;
  FirestoreService._internal();

  // Getter, not a field initializer — see the same note in FirebaseSyncService.
  FirebaseFirestore get _db => FirebaseFirestore.instance;

  CollectionReference get _usersCollection => _db.collection('users');

  Future<ClinicUser?> getUserProfile(String uid) async {
    try {
      final doc = await _usersCollection.doc(uid).get();
      if (doc.exists) {
        return ClinicUser.fromMap(doc.data() as Map<String, dynamic>);
      }
      return null;
    } catch (e) {
      debugPrint('FirestoreService Error (getUserProfile): $e');
      return null;
    }
  }

  Future<void> saveUserProfile(ClinicUser user) async {
    try {
      await _usersCollection.doc(user.id).set(user.toMap(), SetOptions(merge: true));
    } catch (e) {
      debugPrint('FirestoreService Error (saveUserProfile): $e');
      rethrow;
    }
  }

  /// Ensures a default admin exists in Firestore.
  /// This can be called during initialization or when an admin finishes setup.
  Future<void> ensureAdminExists(String uid, String password) async {
    try {
      final admin = await getUserProfile(uid);
      if (admin == null) {
        final newAdmin = ClinicUser(
          id: uid,
          username: 'admin',
          email: 'admin@mikrotik.clinic',
          password: password,
          defaultRole: UserRole.admin,
          permissions: List.from(PermissionProvider.allFeatures),
        );
        await saveUserProfile(newAdmin);
        debugPrint('Firestore: Default admin created in Firestore');
      }
    } catch (e) {
      debugPrint('FirestoreService Error (ensureAdminExists): $e');
    }
  }
  Future<List<ClinicUser>> getSuperAdmins() async {
    try {
      final snapshot = await _usersCollection.where('isSuperAdmin', isEqualTo: true).get();
      return snapshot.docs.map((doc) => ClinicUser.fromMap(doc.data() as Map<String, dynamic>)).toList();
    } catch (e) {
      debugPrint('FirestoreService Error (getSuperAdmins): $e');
      return [];
    }
  }

  Future<void> deleteUserProfile(String uid) async {
    try {
      await _usersCollection.doc(uid).delete();
    } catch (e) {
      debugPrint('FirestoreService Error (deleteUserProfile): $e');
      rethrow;
    }
  }

  Future<void> ensureProfileExists(ClinicUser user) async {
    try {
      final doc = await _usersCollection.doc(user.id).get();
      if (!doc.exists) {
        debugPrint('FirestoreService: Profile ${user.id} missing in cloud. Attempting to create...');
        await saveUserProfile(user);
        debugPrint('FirestoreService: Profile created successfully.');
      }
    } catch (e) {
      debugPrint('FirestoreService Error (ensureProfileExists): $e');
      // If we can't read but can write, try writing anyway
      if (e.toString().contains('permission-denied')) {
         try {
           debugPrint('FirestoreService: Read denied. Attempting blind write for profile ${user.id}...');
           await saveUserProfile(user);
           debugPrint('FirestoreService: Blind write succeeded.');
         } catch (e2) {
           debugPrint('FirestoreService: Blind write also failed: $e2');
         }
      }
    }
  }
}
