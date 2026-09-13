import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

class FirebaseSyncService {
  static final FirebaseSyncService _instance = FirebaseSyncService._internal();
  factory FirebaseSyncService() => _instance;
  FirebaseSyncService._internal();

  // A getter, not a field initializer: `FirebaseFirestore.instance` throws
  // synchronously ([core/no-app]) if Firebase never initialized on this
  // platform/run (e.g. no Linux implementation at all). As a field
  // initializer that throw would fire the instant anything constructs this
  // singleton — including a provider that just holds a reference and never
  // ends up calling a sync method — crashing far from any try/catch. As a
  // getter it's only evaluated inside the methods below, which already
  // catch failures.
  FirebaseFirestore get _firestore => FirebaseFirestore.instance;

  /// Syncs a single document to Firestore.
  /// Returns true if successful.
  Future<bool> syncData(String collection, String id, Map<String, dynamic> data) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        debugPrint('FirebaseSync: WARNING - Attempting to sync to $collection while NOT authenticated in Firebase Auth');
      } else {
        debugPrint('FirebaseSync: Syncing to $collection with UID: ${user.uid}');
      }
      
      await _firestore.collection(collection).doc(id).set(data).timeout(const Duration(seconds: 15));
      debugPrint('FirebaseSync: Successfully synced $id to $collection');
      return true;
    } catch (e) {
      debugPrint('FirebaseSync Error syncing $id to $collection: $e');
      if (e is FirebaseException && e.code == 'permission-denied') {
        final user = FirebaseAuth.instance.currentUser;
        debugPrint('FirebaseSync: Permission Denied for UID: ${user?.uid}. Collection: $collection, DocID: $id');
        debugPrint('FirebaseSync: Check if user is authenticated and has correct permissions in Firestore rules.');
      }
      return false;
    }
  }

  /// Deletes a document from Firestore.
  /// Returns true if successful.
  Future<bool> deleteData(String collection, String id) async {
    try {
      await _firestore.collection(collection).doc(id).delete().timeout(const Duration(seconds: 15));
      debugPrint('FirebaseSync: Deleted $id from $collection');
      return true;
    } catch (e) {
      debugPrint('FirebaseSync Error deleting $id from $collection: $e');
      return false;
    }
  }

  /// Fetches documents from a collection with an optional clinicId filter.
  /// Returns null on error to distinguish from empty collections.
  Future<List<Map<String, dynamic>>?> fetchCollection(String collection, {String? clinicId}) async {
    try {
      Query<Map<String, dynamic>> query = _firestore.collection(collection);
      if (clinicId != null) {
        query = query.where('clinicId', whereIn: [clinicId, 'global']);
      }
      final snapshot = await query.get().timeout(const Duration(seconds: 15));
      debugPrint('FirebaseSync: Fetched ${snapshot.docs.length} docs from $collection (Clinic: $clinicId)');
      return snapshot.docs.map((doc) => doc.data()).toList();
    } catch (e) {
      debugPrint('FirebaseSync Error fetching collection $collection: $e');
      return null;
    }
  }

  /// Fetches a single document from Firestore.
  /// Returns null if not found or on error.
  Future<Map<String, dynamic>?> fetchDocument(String collection, String id) async {
    try {
      final doc = await _firestore.collection(collection).doc(id).get().timeout(const Duration(seconds: 15));
      if (doc.exists) {
        return doc.data();
      }
      return null;
    } catch (e) {
      debugPrint('FirebaseSync Error fetching document $id from $collection: $e');
      return null;
    }
  }

  /// Fetches a collection with pagination and optional clinicId filter.
  Future<QuerySnapshot<Map<String, dynamic>>> fetchCollectionPaginated(
    String collection, {
    int limit = 20,
    DocumentSnapshot? startAfter,
    String? orderByField,
    bool descending = true,
    String? clinicId,
    Map<String, dynamic>? additionalFilters,
  }) async {
    Query<Map<String, dynamic>> query = _firestore.collection(collection);
    
    if (clinicId != null) {
      query = query.where('clinicId', whereIn: [clinicId, 'global']);
    }

    if (orderByField != null) {
      query = query.orderBy(orderByField, descending: descending);
    }
    
    if (startAfter != null) {
      query = query.startAfterDocument(startAfter);
    }
    
    try {
      return await query.limit(limit).get().timeout(const Duration(seconds: 15));
    } catch (e) {
      if (e.toString().contains('failed-precondition') && orderByField != null) {
        debugPrint('FirebaseSync: Missing index for $collection ($clinicId + $orderByField). Falling back to unordered query.');
        // Retry without orderBy
        Query<Map<String, dynamic>> fallbackQuery = _firestore.collection(collection);
        if (clinicId != null) {
          fallbackQuery = fallbackQuery.where('clinicId', whereIn: [clinicId, 'global']);
        }
        if (startAfter != null) {
          fallbackQuery = fallbackQuery.startAfterDocument(startAfter);
        }
        return await fallbackQuery.limit(limit).get().timeout(const Duration(seconds: 15));
      }
      rethrow;
    }
  }

  /// Stream of a collection for real-time updates with optional clinicId filter.
  Stream<List<Map<String, dynamic>>> getCollectionStream(String collection, {String? clinicId}) {
    Query<Map<String, dynamic>> query = _firestore.collection(collection);
    if (clinicId != null) {
      query = query.where('clinicId', whereIn: [clinicId, 'global']);
    }
    return query.snapshots().map(
          (snapshot) => snapshot.docs.map((doc) => doc.data()).toList(),
        );
  }
}
