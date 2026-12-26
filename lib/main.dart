import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';

import 'firebase_options.dart';
import 'data/local_database.dart';
import 'screens/auth_gate.dart';
import 'screens/home_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Windows remains local-only as requested. Android uses Firebase accounts.
  var firebaseEnabled = false;
  if (defaultTargetPlatform == TargetPlatform.android) {
    try {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
      LocalDatabase.cloudSyncEnabled = true;
      firebaseEnabled = true;
    } catch (error) {
      debugPrint('Firebase setup failed; starting with local storage: $error');
    }
  }

  runApp(SmartAttendanceApp(firebaseEnabled: firebaseEnabled));
}

class SmartAttendanceApp extends StatelessWidget {
  const SmartAttendanceApp({required this.firebaseEnabled, super.key});

  final bool firebaseEnabled;

  @override
  Widget build(BuildContext context) {
    const navy = Color(0xFF14213D);
    const teal = Color(0xFF0E9F91);

    return MaterialApp(
      title: 'Smart Attendance',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFFF5F7FA),
        colorScheme: ColorScheme.fromSeed(
          seedColor: teal,
          primary: teal,
          secondary: navy,
          surface: Colors.white,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFFF5F7FA),
          foregroundColor: navy,
          elevation: 0,
          centerTitle: false,
        ),
        fontFamily: 'Roboto',
      ),
      home: firebaseEnabled ? const AuthGate() : const HomeScreen(),
    );
  }
}
