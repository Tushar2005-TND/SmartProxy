import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../data/local_database.dart';
import '../widgets/feature_card.dart';
import '../widgets/app_toast.dart';
import 'attendance_history_screen.dart';
import 'attendance_screen.dart';
import 'reports_screen.dart';
import 'student_registration_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const _navy = Color(0xFF14213D);
  static const _muted = Color(0xFF748094);
  int _studentCount = 0;

  @override
  void initState() {
    super.initState();
    _loadStudentCount();
  }

  Future<void> _loadStudentCount() async {
    try {
      final students = await LocalDatabase.instance.getStudents();
      if (mounted) setState(() => _studentCount = students.length);
    } catch (_) {
      // Leave the count at zero if the local database is not available yet.
    }
  }

  Future<void> _signOut() async {
    try {
      await FirebaseAuth.instance.signOut();
    } catch (error) {
      if (mounted) {
        AppToast.show(
          context,
          'Could not sign out: $error',
          type: ToastType.error,
        );
      }
    }
  }

  void _showComingSoon(BuildContext context, String feature) {
    AppToast.show(
      context,
      ' is coming soon.',
      type: ToastType.info,
      duration: const Duration(seconds: 2),
    );
  }

  Future<void> _openScreen(BuildContext context, Widget screen) async {
    await Navigator.of(context)
        .push<void>(MaterialPageRoute<void>(builder: (_) => screen));
    await _loadStudentCount();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.blur_on_rounded, color: Color(0xFF0E9F91), size: 28),
            SizedBox(width: 9),
            Text(
              'Smart Attendance',
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Notifications',
            onPressed: () => _showComingSoon(context, 'Notifications'),
            icon: const Icon(Icons.notifications_none_rounded),
          ),
          if (LocalDatabase.cloudSyncEnabled)
            IconButton(
              tooltip: 'Sign out',
              onPressed: _signOut,
              icon: const Icon(Icons.logout_rounded),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final horizontal = constraints.maxWidth < 380 ? 18.0 : 24.0;
            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(horizontal, 12, horizontal, 28),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Card(
                        child: ListTile(
                          dense: true,
                          leading: const Icon(
                            Icons.people_outline,
                            color: Color(0xFF0E9F91),
                          ),
                          title: const Text(
                            'Students registered',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                          trailing: Text(
                            '$_studentCount',
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF14213D),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(24),
                          gradient: const LinearGradient(
                            colors: [Color(0xFF14213D), Color(0xFF243B61)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                        ),
                        child: Stack(
                          children: [
                            Positioned(
                              right: -8,
                              top: 0,
                              child: Icon(
                                Icons.face_retouching_natural,
                                size: 132,
                                color: Colors.white.withValues(alpha: 0.08),
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(30),
                                  ),
                                  child: const Text(
                                    'SMART CLASSROOM',
                                    style: TextStyle(
                                      color: Color(0xFFB8F2E9),
                                      fontSize: 10,
                                      letterSpacing: 1.2,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 20),
                                const Text(
                                  'Attendance,\nmade simple.',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 30,
                                    height: 1.12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                const Text(
                                  'Manage your classroom from one easy-to-use place.',
                                  style: TextStyle(
                                    color: Color(0xFFD5DDEC),
                                    fontSize: 14,
                                    height: 1.45,
                                  ),
                                ),
                                const SizedBox(height: 22),
                                FilledButton.icon(
                                  onPressed: () => _openScreen(
                                    context,
                                    const AttendanceScreen(),
                                  ),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFF0E9F91),
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 18,
                                      vertical: 13,
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.camera_alt_rounded,
                                    size: 19,
                                  ),
                                  label: const Text('Take Attendance'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 28),
                      const Text(
                        'Your classroom',
                        style: TextStyle(
                          color: _navy,
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 5),
                      const Text(
                        'Choose what you’d like to do',
                        style: TextStyle(color: _muted, fontSize: 14),
                      ),
                      const SizedBox(height: 16),
                      LayoutBuilder(
                        builder: (context, gridConstraints) {
                          final columns = gridConstraints.maxWidth >= 560
                              ? 2
                              : 1;
                          return GridView.count(
                            crossAxisCount: columns,
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            crossAxisSpacing: 14,
                            mainAxisSpacing: 14,
                            childAspectRatio: columns == 2 ? 2.15 : 2.7,
                            children: [
                              FeatureCard(
                                icon: Icons.person_add_alt_1_rounded,
                                title: 'Register Student',
                                subtitle: 'Add a student to your class',
                                color: const Color(0xFF3977D5),
                                onTap: () => _openScreen(
                                  context,
                                  const StudentRegistrationScreen(),
                                ),
                              ),
                              FeatureCard(
                                icon: Icons.fact_check_rounded,
                                title: 'Take Attendance',
                                subtitle: 'Start a classroom session',
                                color: const Color(0xFF0E9F91),
                                onTap: () => _openScreen(
                                  context,
                                  const AttendanceScreen(),
                                ),
                              ),
                              FeatureCard(
                                icon: Icons.history_rounded,
                                title: 'Attendance History',
                                subtitle: 'Review previous sessions',
                                color: const Color(0xFF8A63D2),
                                onTap: () => _openScreen(
                                  context,
                                  const AttendanceHistoryScreen(),
                                ),
                              ),
                              FeatureCard(
                                icon: Icons.insert_chart_outlined_rounded,
                                title: 'Reports',
                                subtitle: 'See class attendance summaries',
                                color: const Color(0xFFE49A35),
                                onTap: () =>
                                    _openScreen(context, const ReportsScreen()),
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 22),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: const Color(0xFFE9EDF2)),
                        ),
                        child: const Row(
                          children: [
                            CircleAvatar(
                              backgroundColor: Color(0xFFE4F5F2),
                              child: Icon(
                                Icons.tips_and_updates_outlined,
                                color: Color(0xFF0E9F91),
                              ),
                            ),
                            SizedBox(width: 13),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Getting started',
                                    style: TextStyle(
                                      color: _navy,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  SizedBox(height: 4),
                                  Text(
                                    'Register students to prepare your class for attendance.',
                                    style: TextStyle(
                                      color: _muted,
                                      fontSize: 12,
                                      height: 1.4,
                                    ),
                                  ),
                                ],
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
    );
  }
}
