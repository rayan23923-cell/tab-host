import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:provider/provider.dart';
import '../theme/app_theme.dart';
import '../providers/l10n_provider.dart';
import '../providers/clinic_provider.dart';
import 'package:azo_clinic/providers/permission_provider.dart';
import 'package:azo_clinic/widgets/themed_loading_indicator.dart';
import '../models/clinic_user.dart';
import '../services/auth_service.dart';
import '../services/clinic_system_api_service.dart';
import '../services/google_drive_service.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../widgets/health_beauty_loading.dart';
import '../widgets/server_discovery_dialog.dart';
import '../services/https_setup.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

/// Instagram's own brand gradient (as seen on the app icon and the story ring) — kept here only
/// as a small accent (the logo frame, the saved-account rings), matching how sparingly Instagram
/// itself actually uses it: their real login screen is plain white, and only the icon is
/// colorful. Instagram blue is the plain, solid color used everywhere else (the button, links).
const _igGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [
    Color(0xFFFEDA75),
    Color(0xFFFA7E1E),
    Color(0xFFD62976),
    Color(0xFF962FBF),
    Color(0xFF4F5BD5),
  ],
);
const _igBlue = Color(0xFF0095F6);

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
      builder: (dialogContext) => AlertDialog(scrollable: true, 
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
        builder: (context, setState) => AlertDialog(scrollable: true, 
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
      
      // Always attempt the real server login first rather than gating it on connectivity_plus:
      // on a same-device deployment (server and app on the same tablet) it reports "no network"
      // whenever Wi-Fi/mobile data is off, even though loopback to localhost works fine.
      // apiLogin already returns null (rather than throwing) on any failure — wrong password,
      // unreachable server, or a real offline device — so it's always safe to try.
      //
      // clinic-system logs in by email — this saved-session card always has one on file (it's
      // how the account was created in the first place), so there is no separate "email
      // unknown" branch to handle.
      ClinicUser? effectiveUser = await authService.apiLogin(user.email, result);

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
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Colors.black87,
            ),
          ),
        ),
        SizedBox(
          height: 110,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: permissions.savedUsers.length,
            itemBuilder: (context, index) {
              final user = permissions.savedUsers[index];
              return Padding(
                padding: const EdgeInsets.only(right: 18.0),
                child: InkWell(
                  onTap: () => _quickLogin(user),
                  borderRadius: BorderRadius.circular(40),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 64,
                        height: 64,
                        padding: const EdgeInsets.all(2),
                        decoration: const BoxDecoration(gradient: _igGradient, shape: BoxShape.circle),
                        child: Container(
                          padding: const EdgeInsets.all(2),
                          decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                          child: CircleAvatar(
                            radius: 26,
                            backgroundColor: Colors.grey.shade100,
                            child: ClipOval(child: _quickLoginAvatar(user)),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      SizedBox(
                        width: 72,
                        child: Text(
                          user.username,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            const Expanded(child: Divider(color: Color(0xFFE0E0E0))),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0),
              child: Text(l10n.translate('or_divider'), style: const TextStyle(color: Colors.grey, fontSize: 12)),
            ),
            const Expanded(child: Divider(color: Color(0xFFE0E0E0))),
          ],
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _igLoginButton({required String label, required VoidCallback? onPressed, required bool isBusy}) {
    final disabled = onPressed == null;
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: Material(
        color: disabled ? const Color(0xFFB2DFFC) : _igBlue,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onPressed,
          child: Center(
            child: Stack(
              alignment: Alignment.center,
              children: [
                Opacity(
                  opacity: isBusy ? 0 : 1,
                  child: Text(
                    label,
                    style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
                if (isBusy)
                  const SizedBox(height: 18, width: 18, child: ThemedLoadingIndicator(color: Colors.white)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  InputDecoration _igFieldDecoration({required String label}) => InputDecoration(
        hintText: label,
        hintStyle: TextStyle(color: Colors.grey.shade500, fontSize: 14),
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: Colors.grey.shade300)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: Colors.grey.shade300)),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: Colors.grey.shade500),
        ),
        contentPadding: const EdgeInsets.symmetric(vertical: 16, horizontal: 14),
      );

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final isArabic = l10n.locale.languageCode == 'ar';
    return Stack(
      children: [
        Scaffold(
          backgroundColor: Colors.white,
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Top bar: a plain-text language switcher, centered — same understated
                  // placement Instagram's own login uses — with the (non-Instagram) find-server
                  // shortcut tucked in a corner so it doesn't compete for attention.
                  SizedBox(
                    height: 40,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            value: l10n.locale.languageCode,
                            icon: Icon(Icons.keyboard_arrow_down, color: Colors.grey.shade700, size: 18),
                            style: TextStyle(color: Colors.grey.shade800, fontSize: 14),
                            onChanged: (String? newValue) {
                              if (newValue != null) {
                                l10n.setLocale(Locale(newValue));
                              }
                            },
                            items: [
                              DropdownMenuItem(value: 'en', child: Text('English')),
                              DropdownMenuItem(value: 'ar', child: Text('العربية')),
                            ],
                          ),
                        ),
                        Align(
                          alignment: isArabic ? Alignment.centerLeft : Alignment.centerRight,
                          child: IconButton(
                            icon: Icon(Icons.wifi_find, color: Colors.grey.shade600),
                            tooltip: l10n.translate('find_server'),
                            onPressed: () => showDialog(
                              context: context,
                              builder: (context) => const ServerDiscoveryDialog(),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 40),
                  // Logo in a thin gradient-outlined frame — the one deliberate splash of
                  // Instagram's brand color, exactly as sparing as their own real icon.
                  Center(
                    child: Container(
                      width: 88,
                      height: 88,
                      padding: const EdgeInsets.all(2.5),
                      decoration: BoxDecoration(gradient: _igGradient, borderRadius: BorderRadius.circular(22)),
                      child: Container(
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                        padding: const EdgeInsets.all(3),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(17),
                          child: Image.asset(
                            'assets/images/app_icon_new.png',
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) {
                              debugPrint('Logo load error: $error');
                              return const Icon(Icons.medication, size: 40, color: Color(0xFF962FBF));
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Consumer<ClinicProvider>(
                    builder: (context, clinic, child) {
                      return Text(
                        clinic.name,
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.grey.shade800),
                      );
                    },
                  ),
                  const SizedBox(height: 40),
                  Consumer<PermissionProvider>(
                    builder: (context, permissions, child) {
                      return _buildSavedAccounts(permissions);
                    },
                  ),
                  TextField(
                    controller: _userController,
                    textAlign: isArabic ? TextAlign.right : TextAlign.left,
                    decoration: _igFieldDecoration(label: l10n.translate('username_email')),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _passController,
                    obscureText: true,
                    textAlign: isArabic ? TextAlign.right : TextAlign.left,
                    decoration: _igFieldDecoration(label: l10n.translate('password')),
                  ),
                  const SizedBox(height: 20),

                  Builder(
                    builder: (context) {
                      return _igLoginButton(
                        label: l10n.translate('connect'),
                        isBusy: _isLoggingIn,
                        onPressed: _isLoggingIn
                            ? null
                            : () async {
                                    setState(() => _isLoggingIn = true);
                                    try {
                                      final navigator = Navigator.of(context);
                                      final scaffoldMessenger = ScaffoldMessenger.of(context);
                                      
                                      // Unified Hybrid Login Logic
                                      final authService = AuthService();
                                      final permissions = context.read<PermissionProvider>();
                                      
                                      // 1. Attempt login against clinic-system (replaces Firebase Auth).
                                      // Always try this first rather than gating it on
                                      // connectivity_plus: on a same-device deployment (server and
                                      // app on the same tablet) it reports "no network" whenever
                                      // Wi-Fi/mobile data is off, even though loopback to
                                      // localhost works fine — apiLogin has its own timeout and
                                      // returns null on any failure, so it's always safe to try.
                                      // clinic-system logs in by email or by a unique username, so
                                      // staff added with a username only (e.g. a pharmacist) can sign
                                      // in on any device, not just the one they were added on.
                                      ClinicUser? cloudProfile;
                                      if (_userController.text.trim().isNotEmpty) {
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
                                    } catch (e) {
                                      // Unguarded before this fix: a connectivity check or login
                                      // call throwing here (e.g. no D-Bus/NetworkManager on some
                                      // Linux setups, or any other platform error) had no `catch`
                                      // at all — `finally` still reset `_isLoggingIn`, but the
                                      // exception then propagated silently with no feedback shown,
                                      // leaving the user looking at a login screen that just did
                                      // nothing with no indication of what went wrong.
                                      debugPrint('LoginScreen: login failed: $e');
                                      if (mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(content: Text('${l10n.translate('error')}: $e')),
                                        );
                                      }
                                    } finally {
                                      if (mounted) setState(() => _isLoggingIn = false);
                                    }
                                  },
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: TextButton(
                      onPressed: () => _showForgotPasswordDialog(context),
                      child: Text(
                        l10n.translate('forgot_password'),
                        style: TextStyle(color: Colors.grey.shade800, fontSize: 13),
                      ),
                    ),
                  ),
                  if (kIsWeb)
                    Center(
                      child: TextButton.icon(
                        onPressed: () => HttpsSetup.open(),
                        icon: Icon(
                          HttpsSetup.webIsInsecure ? Icons.lock_open_rounded : Icons.verified_user_outlined,
                          size: 18,
                          color: HttpsSetup.webIsInsecure ? Colors.orange.shade800 : Colors.green.shade700,
                        ),
                        label: Text(
                          l10n.isArabic ? 'تنزيل شهادة الاتصال الآمن' : 'Download the secure connection certificate',
                          style: TextStyle(color: Colors.grey.shade800, fontSize: 13),
                        ),
                      ),
                    ),
                ],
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
