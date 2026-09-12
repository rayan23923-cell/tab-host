import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:provider/provider.dart';
import '../providers/router_provider.dart';
import '../theme/app_theme.dart';
import '../providers/l10n_provider.dart';
import '../providers/clinic_provider.dart';
import 'package:azo_clinic/providers/permission_provider.dart';
import 'package:azo_clinic/widgets/themed_loading_indicator.dart';
import '../models/clinic_user.dart';
import '../services/discovery_service.dart';
import '../services/auth_service.dart';
import '../services/clinic_system_api_service.dart';
import '../services/google_drive_service.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../widgets/health_beauty_loading.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _userController = TextEditingController();
  final _passController = TextEditingController();
  
  bool _isLoggingIn = false;

  @override
  void initState() {
    super.initState();
    debugPrint('AZO: LoginScreen initState');
  }

  @override
  void dispose() {
    super.dispose();
  }
  
  void _showForgotPasswordDialog(BuildContext context) {
    final l10n = context.read<L10nProvider>();
    final authService = AuthService();
    final emailController = TextEditingController();

    // Autofill with known email if possible
    // Security: Do not autofill email to prevent information leakage
    // The user must explicitly enter their registered email.

    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.translate('forgot_password')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l10n.translate('enter_email')),
            const SizedBox(height: 16),
            TextField(
              controller: emailController,
              decoration: InputDecoration(
                labelText: l10n.translate('email'),
                prefixIcon: const Icon(Icons.email),
              ),
              keyboardType: TextInputType.emailAddress,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(l10n.translate('cancel')),
          ),
          ElevatedButton(
            onPressed: () async {
              final email = emailController.text.trim();
              if (email.isEmpty || !email.contains('@')) return;
              
              final scaffoldMessenger = ScaffoldMessenger.of(dialogContext);
              final navigator = Navigator.of(dialogContext);
              
              try {
                // Check connectivity first
                final List<ConnectivityResult> connectivity = await (Connectivity().checkConnectivity());
                if (connectivity.contains(ConnectivityResult.none)) {
                   scaffoldMessenger.showSnackBar(
                    SnackBar(content: Text(l10n.translate('no_internet'))),
                  );
                  return;
                }

                await authService.sendPasswordResetEmail(email);
                navigator.pop();
                scaffoldMessenger.showSnackBar(
                  SnackBar(
                    duration: const Duration(seconds: 8),
                    content: Text(l10n.translate('reset_link_sent')),
                    action: SnackBarAction(
                      label: 'Not received?',
                      onPressed: () {
                         if (!mounted) return;
                         showDialog(
                           context: this.context,
                           builder: (context) => AlertDialog(
                             title: const Text('Email Not Received?'),
                             content: const Text(
                               'If you recently changed your email address, you must verify the new email first. '
                               'Check your inbox (and spam) for a verification link sent when you updated your profile.'
                             ),
                             actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
                           ),
                         );
                      },
                    ),
                  ),
                );
              } catch (e) {
                String message = l10n.translate('error');
                if (e is FirebaseAuthException) {
                   // Log the code specifically for debugging
                   debugPrint('!!! FIREBASE RESET ERROR: ${e.code} - ${e.message}');
                   
                   if (e.code == 'user-not-found') {
                     message = l10n.translate('email_not_found');
                   } else if (e.code == 'invalid-email') {
                     message = 'Invalid email address format.';
                   } else if (e.code == 'operation-not-allowed') {
                     message = 'Email service is not enabled in Firebase Console.';
                   } else {
                     message = 'Firebase Error: ${e.message} (${e.code})';
                   }
                } else {
                  message = 'Error: $e';
                }
                scaffoldMessenger.showSnackBar(
                   SnackBar(
                     content: Text(message),
                     duration: const Duration(seconds: 5),
                   ),
                );
              }
            },
            child: Text(l10n.translate('send')),
          ),
        ],
      ),
    );
  }



  /// Renders a saved-user's avatar from clinic-system — same `Image.network` + auth-header
  /// approach as `_avatarImage` in `profile_screen.dart`.
  Widget _quickLoginAvatar(ClinicUser user) {
    final path = user.profileImage;
    if (path == null || !ClinicSystemApiService.isRemoteFileRef(path)) {
      return const Icon(Icons.person, color: AppTheme.primaryColor);
    }
    final api = ClinicSystemApiService();
    return Image.network(
      api.absoluteFileUrl(path),
      width: 50,
      height: 50,
      fit: BoxFit.cover,
      headers: api.fileAuthHeaders,
      errorBuilder: (_, __, ___) => const Icon(Icons.person, color: AppTheme.primaryColor),
    );
  }

  Future<void> _quickLogin(ClinicUser user) async {
    final l10n = context.read<L10nProvider>();
    final passController = TextEditingController();
    bool showPassword = false;

    final result = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Row(
            children: [
              CircleAvatar(
                radius: 15,
                backgroundColor: AppTheme.primaryColor.withOpacity(0.1),
                child: const Icon(Icons.person, size: 18, color: AppTheme.primaryColor),
              ),
              const SizedBox(width: 12),
              Expanded(child: Text(user.username, style: const TextStyle(fontSize: 16))),
            ],
          ),
          content: TextField(
            controller: passController,
            obscureText: !showPassword,
            autofocus: true,
            decoration: InputDecoration(
              hintText: l10n.translate('password'),
              prefixIcon: const Icon(Icons.lock),
              suffixIcon: IconButton(
                icon: Icon(showPassword ? Icons.visibility : Icons.visibility_off),
                onPressed: () => setState(() => showPassword = !showPassword),
              ),
            ),
            onSubmitted: (val) => Navigator.pop(context, val),
          ),
          actionsAlignment: MainAxisAlignment.spaceBetween,
          actions: [
            TextButton(
              onPressed: () {
                final permissions = context.read<PermissionProvider>();
                permissions.forgetUserSession(user.id);
                Navigator.pop(context);
              },
              child: Text(
                l10n.translate('remove_session'),
                style: const TextStyle(color: Colors.red),
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(l10n.translate('cancel')),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: () => Navigator.pop(context, passController.text),
                  child: Text(l10n.translate('login')),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    if (result == null || result.isEmpty) return;

    final permissions = context.read<PermissionProvider>();
    final authService = AuthService();
    final scaffoldMessenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    setState(() {
      _isLoggingIn = true;
      _userController.text = user.username;
      _passController.text = result;
    });

    try {
      // Small delay for visual feedback
      await Future.delayed(const Duration(milliseconds: 300));
      
      final List<ConnectivityResult> connectivityResult = await (Connectivity().checkConnectivity());
      bool isOnline = !connectivityResult.contains(ConnectivityResult.none);

      ClinicUser? effectiveUser;
      if (isOnline) {
        // clinic-system logs in by email — this saved-session card always
        // has one on file (it's how the account was created in the first
        // place), so there is no separate "email unknown" branch to handle.
        effectiveUser = await authService.apiLogin(user.email, result);
      }

      // Fallback to local check
      if (effectiveUser == null) {
        final localUser = permissions.findUserByUsernameOrEmail(user.username);
        if (localUser != null && localUser.password == result) {
          effectiveUser = localUser;
        }
      }

      if (effectiveUser != null) {
        await permissions.setCurrentUser(effectiveUser);
        if (mounted) {
          navigator.pushNamedAndRemoveUntil('/', (route) => false);
        }
      } else {
        scaffoldMessenger.showSnackBar(
          SnackBar(content: Text(l10n.translate('invalid_credentials'))),
        );
      }
    } catch (e) {
       scaffoldMessenger.showSnackBar(
        SnackBar(content: Text('${l10n.translate('error')}: $e')),
      );
    } finally {
      if (mounted) setState(() => _isLoggingIn = false);
    }
  }

  Widget _buildSavedAccounts(PermissionProvider permissions) {
    final l10n = context.read<L10nProvider>();
    if (permissions.savedUsers.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16.0),
          child: Text(
            l10n.translate('recently_logged_in'),
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: AppTheme.primaryColor.withOpacity(0.8),
            ),
          ),
        ),
        SizedBox(
          height: 120,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: permissions.savedUsers.length,
            itemBuilder: (context, index) {
              final user = permissions.savedUsers[index];
              return Padding(
                padding: const EdgeInsets.only(right: 16.0),
                child: InkWell(
                  onTap: () => _quickLogin(user),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    width: 100,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.05),
                          blurRadius: 8,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Stack(
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(12.0),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              CircleAvatar(
                                radius: 25,
                                backgroundColor: AppTheme.primaryColor.withOpacity(0.1),
                                child: ClipOval(child: _quickLoginAvatar(user)),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                user.username,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 24),
        Row(
          children: [
            Expanded(child: Divider()),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0),
              child: Text(l10n.translate('or_divider'), style: const TextStyle(color: Colors.grey, fontSize: 12)),
            ),
            Expanded(child: Divider()),
          ],
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    return Stack(
      children: [
        Scaffold(
          body: Container(
        // Removed gradient background
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Language Dropdown
                    Align(
                      alignment: Alignment.topRight,
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: l10n.locale.languageCode,
                          icon: const Icon(Icons.language, color: AppTheme.primaryColor),
                          onChanged: (String? newValue) {
                            if (newValue != null) {
                              l10n.setLocale(Locale(newValue));
                            }
                          },
                          items: const [
                            DropdownMenuItem(
                              value: 'en',
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text('🇺🇸 English'),
                                ],
                              ),
                            ),
                            DropdownMenuItem(
                              value: 'ar',
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text('🇮🇶 العربية'),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    Image.asset(
                      'assets/images/app_icon_new.png', 
                      height: 120,
                      errorBuilder: (context, error, stackTrace) {
                        debugPrint('Logo load error: $error');
                        return Icon(
                          Icons.medication,
                          size: 120,
                          color: AppTheme.primaryColor,
                        );
                      },
                    ),
                    const SizedBox(height: 24),
                    Consumer<ClinicProvider>(
                      builder: (context, clinic, child) {
                        return Text(
                          clinic.name,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: AppTheme.primaryColor,
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 32),
                    Consumer<PermissionProvider>(
                      builder: (context, permissions, child) {
                        return _buildSavedAccounts(permissions);
                      },
                    ),
                    TextField(
                      controller: _userController,
                      decoration: InputDecoration(
                        labelText: l10n.translate('username_email'),
                        prefixIcon: const Icon(Icons.person),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _passController,
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: l10n.translate('password'),
                        prefixIcon: const Icon(Icons.lock),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () => _showForgotPasswordDialog(context),
                      child: Text(l10n.translate('forgot_password')),
                    ),
                    const SizedBox(height: 32),

                    if (kIsWeb)
                      Container(
                        padding: const EdgeInsets.all(8),
                        margin: const EdgeInsets.only(bottom: 16),
                        decoration: BoxDecoration(
                          color: Colors.red.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'Windows is required for API access. Web is not supported.',
                          style: TextStyle(color: Colors.red, fontSize: 12),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    Consumer<RouterProvider>(
                      builder: (context, provider, child) {
                        return SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                            onPressed: (provider.isLoading || _isLoggingIn || kIsWeb)
                                ? null
                                : () async {
                                    setState(() => _isLoggingIn = true);
                                    try {
                                      final navigator = Navigator.of(context);
                                      final scaffoldMessenger = ScaffoldMessenger.of(context);
                                      
                                      // Unified Hybrid Login Logic
                                      final authService = AuthService();
                                      final permissions = context.read<PermissionProvider>();
                                      
                                      // 0. Check Connectivity
                                      final List<ConnectivityResult> connectivityResult = await (Connectivity().checkConnectivity());
                                      bool isOnline = !connectivityResult.contains(ConnectivityResult.none);
                                      
                                      // 1. Attempt login against clinic-system (replaces Firebase Auth).
                                      // clinic-system logs in by email; a bare username typed here
                                      // (e.g. "admin") won't resolve — the field still accepts either
                                      // visually, but only an email reaches the server.
                                      ClinicUser? cloudProfile;
                                      if (isOnline && _userController.text.contains('@')) {
                                        cloudProfile = await authService.apiLogin(
                                          _userController.text.trim(),
                                          _passController.text,
                                        );
                                        // No profile back and the server was reachable means the
                                        // credentials were genuinely wrong — say so now instead of
                                        // silently falling through to a local check that will also
                                        // fail, so the message is specific.
                                        if (cloudProfile == null) {
                                          final localUser = permissions.findUserByUsernameOrEmail(_userController.text);
                                          if (localUser == null) {
                                            scaffoldMessenger.showSnackBar(
                                              SnackBar(content: Text(l10n.translate('user_not_found'))),
                                            );
                                            return;
                                          }
                                        }
                                      }
                                      
                                      // 2. Attempt Local Validation (If offline or cloud failed)
                                      ClinicUser? localProfile;
                                      if (cloudProfile == null) {
                                         localProfile = permissions.findUserByUsernameOrEmail(_userController.text);
                                         if (localProfile != null && localProfile.password != _passController.text) {
                                           localProfile = null; // Password mismatch
                                         }
                                      }

                                      // 3. Determine Effective Profile
                                      ClinicUser? effectiveUser = cloudProfile ?? localProfile;
                                      
                                      if (effectiveUser != null) {
                                        // Set current user (triggering local save and background sync)
                                        await permissions.setCurrentUser(effectiveUser);
                                        
                                        // Explicitly navigate to root to trigger AuthWrapper rebuild
                                        if (mounted) {
                                          navigator.pushNamedAndRemoveUntil('/', (route) => false);
                                        }
                                        return;
                                      } else {
                                          scaffoldMessenger.showSnackBar(
                                            SnackBar(content: Text(l10n.translate('invalid_credentials'))),
                                          );
                                      }
                                    } finally {
                                      if (mounted) setState(() => _isLoggingIn = false);
                                    }
                                  },
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                Opacity(
                                  opacity: (provider.isLoading || _isLoggingIn) ? 0 : 1,
                                  child: Text(l10n.translate('connect')),
                                ),
                                if (provider.isLoading || _isLoggingIn)
                                  const SizedBox(
                                    height: 20,
                                    width: 20,
                                    child: ThemedLoadingIndicator(color: Colors.white),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),

                  ],
                ),
              ),
            ),
          ),
        ),

        if (_isLoggingIn)
          const HealthBeautyLoading(message: 'Authenticating...'),
      ],
    );
  }
}
