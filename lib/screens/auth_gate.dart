import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../data/local_database.dart';
import 'auth_screen.dart';
import 'home_screen.dart';

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.idTokenChanges(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const _AuthLoading(message: 'Could not check your account.');
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const _AuthLoading(message: 'Loading your account…');
        }
        final user = snapshot.data ?? FirebaseAuth.instance.currentUser;
        if (user == null || user.isAnonymous) {
          return const AuthScreen();
        }
        return _AccountHome(key: ValueKey(user.uid));
      },
    );
  }
}

class _AccountHome extends StatefulWidget {
  const _AccountHome({super.key});

  @override
  State<_AccountHome> createState() => _AccountHomeState();
}

class _AccountHomeState extends State<_AccountHome> {
  late final Future<void> _load = _loadAccountData();

  Future<void> _loadAccountData() async {
    try {
      await LocalDatabase.instance.syncCloudDataToLocal();
    } catch (error) {
      debugPrint('Could not download account data: $error');
    }
    await LocalDatabase.instance.syncExistingDataToCloud();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _load,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const _AuthLoading(message: 'Loading your students…');
        }
        return const HomeScreen();
      },
    );
  }
}

class _AuthLoading extends StatelessWidget {
  const _AuthLoading({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text(message),
          ],
        ),
      ),
    );
  }
}
