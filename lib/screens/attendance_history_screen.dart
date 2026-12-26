import 'package:flutter/material.dart';

import '../data/local_database.dart';

class AttendanceHistoryScreen extends StatelessWidget {
  const AttendanceHistoryScreen({super.key});

  Future<List<_DayAttendance>> _loadHistory() async {
    final result = await Future.wait([
      LocalDatabase.instance.getAttendance(),
      LocalDatabase.instance.getStudents(),
    ]);
    final records = result[0];
    final students = result[1];
    final attendanceByDay = <String, Map<int, _HistoryStudent>>{};

    for (final record in records) {
      final date = record['date'].toString();
      final studentId = record['student_id'] as int;
      attendanceByDay.putIfAbsent(date, () => {})[studentId] = _HistoryStudent(
        name: record['name'].toString(),
        studentNumber: record['student_number'].toString(),
        division: (record['division'] ?? 'Unassigned').toString(),
        isPresent: record['status'] == 'present',
        markedAt: DateTime.tryParse(record['marked_at']?.toString() ?? '')
            ?.toLocal(),
      );
    }

    final dates = attendanceByDay.keys.toList()..sort((a, b) => b.compareTo(a));
    return dates.map((date) {
      final dayStudents = attendanceByDay[date]!;
      for (final student in students) {
        final createdAt = student['created_at']?.toString() ?? '';
        if (createdAt.length >= 10 &&
            createdAt.substring(0, 10).compareTo(date) > 0) {
          continue;
        }
        final studentId = student['id'] as int;
        dayStudents.putIfAbsent(
          studentId,
          () => _HistoryStudent(
            name: student['name'].toString(),
            studentNumber: student['student_number'].toString(),
            division: (student['division'] ?? 'Unassigned').toString(),
            isPresent: false,
            markedAt: null,
          ),
        );
      }
      final sortedStudents = dayStudents.values.toList()
        ..sort((a, b) {
          final aNumber = int.tryParse(a.studentNumber);
          final bNumber = int.tryParse(b.studentNumber);
          if (aNumber != null && bNumber != null) {
            return aNumber.compareTo(bNumber);
          }
          return a.studentNumber.compareTo(b.studentNumber);
        });
      return _DayAttendance(date: date, students: sortedStudents);
    }).toList();
  }

  String _formatDate(String value) {
    final date = DateTime.tryParse(value);
    if (date == null) return value;
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
  }

  String _formatTime(BuildContext context, DateTime? value) {
    if (value == null) return 'Time not recorded';
    return TimeOfDay.fromDateTime(value).format(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Attendance History')),
      body: FutureBuilder<List<_DayAttendance>>(
        future: _loadHistory(),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Text('Could not load history: ${snapshot.error}'),
            );
          }
          final days = snapshot.data ?? [];
          if (days.isEmpty) {
            return const Center(child: Text('No attendance records yet.'));
          }

          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: days.length,
            itemBuilder: (context, index) {
              final day = days[index];
              return Card(
                margin: const EdgeInsets.only(bottom: 12),
                elevation: 1,
                color: Theme.of(context).colorScheme.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: ExpansionTile(
                  initiallyExpanded: false,
                  tilePadding: const EdgeInsets.symmetric(horizontal: 16),
                  childrenPadding: const EdgeInsets.only(bottom: 8),
                  leading: const CircleAvatar(
                    backgroundColor: Color(0xFFE4F5F2),
                    child: Icon(
                      Icons.calendar_month_outlined,
                      color: Color(0xFF0E9F91),
                    ),
                  ),
                  title: Text(
                    _formatDate(day.date),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Wrap(
                    spacing: 16,
                    runSpacing: 4,
                    children: [
                      Text('Total students: ${day.students.length}'),
                      Text('Absent: ${day.absentCount}'),
                    ],
                  ),
                  children: [
                    if (day.students.isEmpty)
                      const ListTile(
                        title: Text(
                          'No students were registered on this date.',
                        ),
                      )
                    else
                      ...day.students.map((student) {
                        final color = student.isPresent
                            ? const Color(0xFF0E806F)
                            : const Color(0xFFB42318);
                        final markedTime = _formatTime(
                          context,
                          student.markedAt,
                        );
                        return ListTile(
                          dense: true,
                          leading: CircleAvatar(
                            radius: 18,
                            backgroundColor: student.isPresent
                                ? const Color(0xFFE4F5F2)
                                : const Color(0xFFFFECEC),
                            child: Icon(
                              student.isPresent
                                  ? Icons.check_rounded
                                  : Icons.close_rounded,
                              color: color,
                              size: 20,
                            ),
                          ),
                          title: Text('${student.name} • $markedTime'),
                          subtitle: Text(
                            'Roll number: ${student.studentNumber} • ${student.division}',
                          ),
                          trailing: Text(
                            student.isPresent ? 'Present' : 'Absent',
                            style: TextStyle(
                              color: color,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        );
                      }),
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          _DailyCount(
                            label: 'Total students',
                            count: day.students.length,
                            color: const Color(0xFF14213D),
                          ),
                          _DailyCount(
                            label: 'Absent',
                            count: day.absentCount,
                            color: const Color(0xFFB42318),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _DayAttendance {
  const _DayAttendance({required this.date, required this.students});

  final String date;
  final List<_HistoryStudent> students;

  int get absentCount => students.where((student) => !student.isPresent).length;
}

class _HistoryStudent {
  const _HistoryStudent({
    required this.name,
    required this.studentNumber,
    required this.division,
    required this.isPresent,
    required this.markedAt,
  });

  final String name;
  final String studentNumber;
  final String division;
  final bool isPresent;
  final DateTime? markedAt;
}

class _DailyCount extends StatelessWidget {
  const _DailyCount({
    required this.label,
    required this.count,
    required this.color,
  });

  final String label;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('$label: ', style: const TextStyle(fontWeight: FontWeight.w600)),
        Text(
          count.toString(),
          style: TextStyle(color: color, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}
