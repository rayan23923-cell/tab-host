import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import '../utils/connectivity_helper.dart';
import 'firestore_service.dart';
import 'clinic_system_api_service.dart';
import '../models/clinic_user.dart';
import '../providers/permission_provider.dart' show UserRole;

class AuthService {
  static final AuthService _instance = AuthService._internal();
  factory AuthService() => _instance;
  AuthService._internal();

  // Getter, not a field initializer — see the same note in FirebaseSyncService.
  FirebaseAuth get _auth => FirebaseAuth.instance;
  final ConnectivityHelper _connectivity = ConnectivityHelper();

  User? get currentUser => _auth.currentUser;
  Stream<User?> get authStateChanges => _auth.authStateChanges();

  Future<bool> isConnected() async {
    return await _connectivity.isConnected();
  }

  Future<UserCredential?> signIn(String email, String password) async {
    try {
      final credential = await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      return credential;
    } on FirebaseAuthException catch (e) {
      debugPrint('AuthService Error: ${e.code} - ${e.message}');
      if (kDebugMode) debugPrint('AuthService Full Stack: ${StackTrace.current}');
      rethrow;
    } catch (e) {
      debugPrint('AuthService General Error: $e');
      rethrow;
    }
  }

  Future<void> signOut() async {
    await _auth.signOut();
  }

  Future<void> sendPasswordResetEmail(String email) async {
    try {
      debugPrint('AuthService: Requesting password reset for $email');
      await _auth.sendPasswordResetEmail(email: email);
      debugPrint('AuthService: Password reset email sent successfully to $email');
    } on FirebaseAuthException catch (e) {
      debugPrint('AuthService Reset Error: ${e.code} - ${e.message}');
      rethrow;
    } catch (e) {
      debugPrint('AuthService General Reset Error: $e');
      rethrow;
    }
  }

  Future<void> updateEmail(String newEmail) async {
    try {
      final user = _auth.currentUser;
      if (user != null) {
        debugPrint('AuthService: Requesting email update to $newEmail for user ${user.uid}');
        // verifyBeforeUpdateEmail is the modern, secure way.
        // It sends a verification email to the NEW address.
        // The change only takes effect AFTER the user clicks the link.
        await user.verifyBeforeUpdateEmail(newEmail);
        debugPrint('AuthService: Email update verification link sent to $newEmail');
      } else {
        debugPrint('AuthService: Update email failed - No user logged into Firebase');
      }
    } on FirebaseAuthException catch (e) {
      debugPrint('AuthService Email Update Error: ${e.code} - ${e.message}');
      rethrow;
    } catch (e) {
      debugPrint('AuthService General Email Update Error: $e');
      rethrow;
    }
  }

  Future<UserCredential?> signUp(String email, String password) async {
    FirebaseApp? secondaryApp;
    try {
      debugPrint('AuthService: Creating user $email in Firebase Auth (Secondary App)');
      
      // Initialize a secondary app to avoid signing out the current user
      try {
        secondaryApp = Firebase.app('SecondaryApp');
      } catch (e) {
        secondaryApp = await Firebase.initializeApp(
          name: 'SecondaryApp',
          options: Firebase.app().options,
        );
      }

      final secondaryAuth = FirebaseAuth.instanceFor(app: secondaryApp);
      
      final credential = await secondaryAuth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      
      debugPrint('AuthService: User $email created successfully via Secondary App');
      
      // We don't need to sign out of the secondary app, but we should probably delete the app instance if we want to be clean,
      // or keep it reuse. Reusing is better for performance.
      
      return credential;
    } on FirebaseAuthException catch (e) {
      debugPrint('AuthService Sign-Up Error: ${e.code} - ${e.message}');
      rethrow;
    } catch (e) {
      debugPrint('AuthService General Sign-Up Error: $e');
      rethrow;
    }
  }

  /// Logs in against clinic-system (see `clinic-system/` in this repository)
  /// instead of Firebase Auth, and builds the `ClinicUser` straight from its
  /// response — replaces `cloudLogin` + `FirestoreService().getUserProfile`
  /// as the source of truth for who's logged in. Returns null on any
  /// failure (network error, wrong credentials, disabled account) rather
  /// than throwing, matching how callers already treat a failed cloud
  /// login: fall through to the local/offline check.
  Future<ClinicUser?> apiLogin(String email, String password) async {
    try {
      final user = await ClinicSystemApiService().login(email, password);
      return ClinicUser(
        id: user['id'] as String,
        username: user['username'] as String,
        email: user['email'] as String,
        // Kept only so the existing local/offline fallback (which compares
        // ClinicUser.password directly) keeps working; never sent anywhere
        // — the server only ever sees this password hashed, once, at login.
        password: password,
        defaultRole: _roleFromServerName(user['defaultRole'] as String),
        permissions: List<String>.from(user['permissions'] as List? ?? []),
        clinicId: user['clinicId'] as String,
        isSuperAdmin: user['isSuperAdmin'] as bool? ?? false,
        profileImage: user['profileImage'] as String?,
      );
    } catch (e) {
      debugPrint('AuthService: apiLogin failed: $e');
      return null;
    }
  }

  /// clinic-system's `UserRole` enum names (`ADMIN`, `XRAY_TECHNICIAN`, ...)
  /// to this app's Dart enum (`UserRole.admin`, `UserRole.xrayTechnician`, ...).
  UserRole _roleFromServerName(String name) {
    switch (name) {
      case 'ADMIN':
        return UserRole.admin;
      case 'DOCTOR':
        return UserRole.doctor;
      case 'RECEPTION':
        return UserRole.reception;
      case 'ACCOUNTANT':
        return UserRole.accountant;
      case 'PHARMACIST':
        return UserRole.pharmacist;
      case 'LABORATORY':
        return UserRole.laboratory;
      case 'COSMETIC':
        return UserRole.cosmetic;
      case 'XRAY_TECHNICIAN':
        return UserRole.xrayTechnician;
      case 'DENTIST':
        return UserRole.dentist;
      default:
        debugPrint('AuthService: unknown server role "$name", defaulting to reception');
        return UserRole.reception;
    }
  }

  /// Specialized login for Cloud Sync.
  /// If username is 'admin', it tries to login as admin@clinic.local
  /// EXCEPT if a different email is provided or known.
  Future<UserCredential?> cloudLogin(String username, String password, {String? targetEmail}) async {
    final online = await isConnected();
    if (!online) return null;

    String email = targetEmail ?? username;
    if (targetEmail == null) {
      if (username == 'admin') {
        email = 'admin@mikrotik.clinic';
      } else if (!username.contains('@')) {
        // Default domain if not provided
        email = '$username@clinic.local';
      }
    }

    try {
      final credential = await signIn(email, password);
      return credential;
    } catch (e) {
      debugPrint('Cloud Login Error: $e');
      rethrow;
    }
  }
}
