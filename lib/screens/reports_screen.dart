import 'package:flutter/material.dart';

import '../data/local_database.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  List<Map<String, Object?>> _students = [];
  List<Map<String, Object?>> _attendance = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final students = await LocalDatabase.instance.getStudents();
    final attendance = await LocalDatabase.instance.getAttendance();
    if (!mounted) return;
    setState(() {
      _students = students;
      _attendance = attendance;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final sessions = _attendance.map((record) => record['date']).toSet().length;
    final presentCount = _attendance
        .where((record) => record['status'] == 'present')
        .length;

    return Scaffold(
      appBar: AppBar(title: const Text('Attendance Reports')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 100,
                          child: _SummaryCard(
                            label: 'Students',
                            value: '${_students.length}',
                            icon: Icons.people_outline,
                            color: const Color(0xFF3977D5),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: SizedBox(
                          height: 100,
                          child: _SummaryCard(
                            label: 'Days',
                            value: '$sessions',
                            icon: Icons.calendar_month_outlined,
                            color: const Color(0xFF8A63D2),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _SummaryCard(
                    label: 'Present marks',
                    value: '$presentCount',
                    icon: Icons.fact_check_outlined,
                    color: const Color(0xFF0E9F91),
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    'Percentage of attendance',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  if (_students.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: Text('Register students to see a report.'),
                    )
                  else
                    ..._students.map((student) {
                      final id = student['id'];
                      final records = _attendance
                          .where((record) => record['student_id'] == id)
                          .toList();
                      final present = records
                          .where((record) => record['status'] == 'present')
                          .length;
                      final percent = records.isEmpty
                          ? 0
                          : (present * 100 / records.length).round();
                      return Card(
                        child: ListTile(
                          title: Text(student['name'].toString()),
                          subtitle: Text(
                            'Roll number: ${student['student_number']}\n'
                            '$present present of ${records.length} recorded days',
                          ),
                          trailing: Text(
                            '$percent%',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                            ),
                          ),
                        ),
                      );
                    }),
                  const SizedBox(height: 12),
                  const Text(
                    'Reports use attendance saved on this device.',
                    style: TextStyle(color: Colors.black54, fontSize: 12),
                  ),
                ],
              ),
            ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: color.withValues(alpha: 0.12),
              child: Icon(icon, color: color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    label,
                    style: const TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
