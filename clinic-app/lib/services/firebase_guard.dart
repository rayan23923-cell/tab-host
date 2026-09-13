import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

/// True once `Firebase.initializeApp()` has actually succeeded for this run.
/// `FirebaseAuth.instance` (and anything built on it, like `.currentUser`)
/// throws synchronously otherwise (`[core/no-app] No Firebase App '[DEFAULT]'
/// has been created`) — that's fatal the moment it happens during a widget
/// build, not just when a Firebase-specific feature is used. `main()` already
/// swallows a failed `Firebase.initializeApp()` call (there's no Linux
/// platform implementation at all, for one), but every other call site
/// touching `FirebaseAuth.instance` needs the same guard, since none of them
/// know whether that call actually succeeded.
bool get isFirebaseReady => Firebase.apps.isNotEmpty;

/// `FirebaseAuth.instance.currentUser`, or null when Firebase never
/// initialized on this platform/run — never throws.
User? get safeFirebaseUser => isFirebaseReady ? FirebaseAuth.instance.currentUser : null;
