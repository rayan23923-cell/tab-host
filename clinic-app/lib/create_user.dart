import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'firebase_options.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  runApp(const MaterialApp(home: CreateUserScreen()));
}

class CreateUserScreen extends StatefulWidget {
  const CreateUserScreen({super.key});

  @override
  State<CreateUserScreen> createState() => _CreateUserScreenState();
}

class _CreateUserScreenState extends State<CreateUserScreen> {
  String _status = 'Idle';
  final String _email = 'rayan23923@gmail.com';
  // Note: Using a temporary strong password for registration
  final String _tempPassword = 'ResetPassword123!';

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(seconds: 3), _registerUser);
  }

  Future<void> _registerUser() async {
    print('!!! STATUS: Attempting to register $_email in Firebase Auth...');
    setState(() => _status = 'Registering $_email...');
    try {
      final credential = await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: _email,
        password: _tempPassword,
      );
      print('!!! RESULT: SUCCESS - User ${credential.user?.uid} created for $_email');
      setState(() => _status = 'SUCCESS: User registered! Now you can trigger a password reset.');
    } on FirebaseAuthException catch (e) {
      if (e.code == 'email-already-in-use') {
        print('!!! RESULT: INFO - Email already exists in Auth. This is good.');
        setState(() => _status = 'INFO: Email already exists in Firebase Auth. You can proceed with password reset.');
      } else {
        print('!!! RESULT: FIREBASE ERROR - ${e.code}: ${e.message}');
        setState(() => _status = 'FIREBASE ERROR: ${e.code}\n${e.message}');
      }
    } catch (e) {
      print('!!! RESULT: GENERAL ERROR - $e');
      setState(() => _status = 'GENERAL ERROR: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Firebase User Creator')),
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('Target Account: $_email', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            const SizedBox(height: 20),
            Text('Status: $_status', textAlign: TextAlign.center),
            const SizedBox(height: 40),
            const Text('After success, go to Login Screen and use Forgot Password.', 
              textAlign: TextAlign.center, 
              style: TextStyle(fontStyle: FontStyle.italic)
            ),
          ],
        ),
      ),
    );
  }
}
