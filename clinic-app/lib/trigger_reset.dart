import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'firebase_options.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  runApp(const MaterialApp(home: EmailTriggerScreen()));
}

class EmailTriggerScreen extends StatefulWidget {
  const EmailTriggerScreen({super.key});

  @override
  State<EmailTriggerScreen> createState() => _EmailTriggerScreenState();
}

class _EmailTriggerScreenState extends State<EmailTriggerScreen> {
  String _status = 'Idle';
  final String _email = 'rayan23923@gmail.com';

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(seconds: 3), _triggerReset);
  }

  Future<void> _triggerReset() async {
    print('!!! STATUS: Sending reset email to $_email...');
    setState(() => _status = 'Sending reset email to $_email...');
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: _email);
      print('!!! RESULT: SUCCESS - Reset email sent to $_email');
      setState(() => _status = 'SUCCESS: Reset email sent to $_email. Check inbox/spam.');
    } on FirebaseAuthException catch (e) {
      print('!!! RESULT: FIREBASE ERROR - ${e.code}: ${e.message}');
      setState(() => _status = 'FIREBASE ERROR: ${e.code}\n${e.message}');
    } catch (e) {
      print('!!! RESULT: GENERAL ERROR - $e');
      setState(() => _status = 'GENERAL ERROR: $e');
    }
  }

  Future<void> _triggerVerification() async {
    // Note: Verification requires being logged in. 
    // This script is mostly for password reset which is unauthenticated.
    setState(() => _status = 'Password reset trigger is the primary test for email delivery without login.');
    await _triggerReset();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Firebase Email Debugger')),
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('Target Email: $_email', style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 20),
            Text('Status: $_status', textAlign: TextAlign.center),
            const SizedBox(height: 40),
            ElevatedButton(
              onPressed: _triggerReset,
              child: const Text('Send Password Reset Email'),
            ),
          ],
        ),
      ),
    );
  }
}
