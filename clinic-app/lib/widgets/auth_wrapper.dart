import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:provider/provider.dart';
import '../providers/permission_provider.dart';
import '../providers/queue_provider.dart';
import '../screens/login_screen.dart';
import '../screens/dashboard_screen.dart';
import '../services/auth_service.dart';
import '../providers/router_provider.dart';
import '../screens/main_shell.dart';
import '../screens/super_admin_dashboard.dart';
import 'health_beauty_loading.dart';

class AuthWrapper extends StatefulWidget {
  const AuthWrapper({super.key});

  @override
  State<AuthWrapper> createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper> {
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _checkSession();
  }

  Future<void> _checkSession() async {
    debugPrint('AuthWrapper: _checkSession starting (Optimized)');
    final stopwatch = Stopwatch()..start();
    
    try {
      final permissions = context.read<PermissionProvider>();
      final queue = context.read<QueueProvider>();

      // Serialized initialization to prevent potential race conditions/crashes on Windows
      debugPrint('AuthWrapper: Initializing PermissionProvider...');
      await permissions.initialize().timeout(const Duration(seconds: 10), onTimeout: () {
        debugPrint('AuthWrapper: PermissionProvider initialize reached timeout (proceeding)');
      });
      debugPrint('AuthWrapper: PermissionProvider ready');

      debugPrint('AuthWrapper: Initializing QueueProvider...');
      await queue.initialize().timeout(const Duration(seconds: 5), onTimeout: () {
        debugPrint('AuthWrapper: QueueProvider initialize reached timeout (proceeding)');
      });
      debugPrint('AuthWrapper: QueueProvider ready');

      debugPrint('AuthWrapper: Core providers initialized in ${stopwatch.elapsedMilliseconds}ms');

      // Small tick for UI stability
      await Future.delayed(const Duration(milliseconds: 100)); 

      if (!mounted) return;
      
      if (permissions.currentUser != null) {
        debugPrint('AuthWrapper: Current user found: ${permissions.currentUser!.id}');
        _backgroundSync(permissions);
      }
      
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
      debugPrint('AuthWrapper: Auth flow complete in ${stopwatch.elapsedMilliseconds}ms');
    } catch (e, stack) {
      debugPrint('AuthWrapper Error: $e');
      debugPrint(stack.toString());
      setState(() {
        _isLoading = false;
      });
    }
  }
  
  void _backgroundSync(PermissionProvider permissions) async {
     // Trigger global sync if possible (e.g. check router connection)
     // This is "fire and forget" logic to update data while user uses the app
     final auth = AuthService();
     if (await auth.isConnected()) {
        // Online sync logic handled in PermissionProvider usually
     }
  }

  @override
  Widget build(BuildContext context) {
    debugPrint('AZO: AuthWrapper build START (_isLoading: $_isLoading)');
    if (_isLoading) {
      debugPrint('AZO: AuthWrapper returning loading widget');
      return const Scaffold(body: Center(child: CircularProgressIndicator(color: Colors.red))); // DEBUG: Simple loading
    }

    debugPrint('AZO: AuthWrapper watching PermissionProvider...');
    final currentUser = context.watch<PermissionProvider>().currentUser;
    debugPrint('AZO: AuthWrapper currentUser: ${currentUser?.id}');
    
    if (currentUser != null) {
      debugPrint('AZO: AuthWrapper user found, checking super admin status...');
      // Check if user is super admin
      if (currentUser.isSuperAdmin && context.watch<PermissionProvider>().controlledClinic == null) {
        debugPrint('AZO: AuthWrapper returning SuperAdminDashboard');
        return const SuperAdminDashboard();
      }
      
      // Regular users or super admins "controlling" a clinic go to main shell
      debugPrint('AZO: AuthWrapper returning MainShell');
      return const MainShell();
    }
    
    debugPrint('AZO: AuthWrapper returning LoginScreen');
    return const LoginScreen();
  }
}
