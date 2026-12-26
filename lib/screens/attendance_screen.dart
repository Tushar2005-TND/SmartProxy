import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../data/face_recognition_service.dart';
import '../data/local_database.dart';
import '../widgets/app_toast.dart';
import 'student_registration_screen.dart';

class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({super.key});

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  final _imagePicker = ImagePicker();
  List<Map<String, Object?>> _students = [];
  final Map<int, bool> _present = {};
  DateTime _date = DateTime.now();
  bool _loading = true;
  bool _saving = false;
  bool _scanning = false;
  int _enrolledFaceCount = 0;
  String? _setupMessage;

  bool get _faceRecognitionSupported =>
      FaceRecognitionService.instance.isSupported;

  @override
  void initState() {
    super.initState();
    _loadStudents();
  }

  Future<void> _loadStudents() async {
    try {
      final students = await LocalDatabase.instance.getStudents();
      final savedAttendance = await LocalDatabase.instance.getAttendanceForDate(
        date: _date,
      );
      final enrollmentErrors = <String>[];
      var enrolledCount = 0;

      if (_faceRecognitionSupported && students.isNotEmpty) {
        var matcherReady = false;
        try {
          await FaceRecognitionService.instance.initialize();
          await FaceRecognitionService.instance
              .removeEnrollmentsForMissingStudents(
                students.map((student) => student['id'].toString()).toSet(),
              );
          matcherReady = true;
        } catch (error) {
          enrollmentErrors.add('Face recognition setup failed: $error');
        }

        if (matcherReady) {
          for (final student in students) {
            final photoPath = student['photo_path'] as String?;
            final name = student['name'].toString();
            if (photoPath == null || !await File(photoPath).exists()) {
              enrollmentErrors.add('$name has no saved photo');
              continue;
            }

            try {
              await FaceRecognitionService.instance.enrollStudent(
                studentId: student['id'].toString(),
                photoPath: photoPath,
                name: name,
              );
              enrolledCount++;
            } catch (error) {
              enrollmentErrors.add('$name could not be enrolled: $error');
            }
          }
        }
      }

      if (!mounted) return;
      setState(() {
        _students = students;
        _enrolledFaceCount = enrolledCount;
        for (final student in students) {
          final studentId = student['id'] as int;
          _present[studentId] = savedAttendance[studentId] ?? false;
        }
        _setupMessage = !_faceRecognitionSupported
            ? 'Automatic face recognition is available on Android and iPhone. '
                  'You can still mark attendance manually on this device.'
            : enrollmentErrors.isEmpty
            ? null
            : enrollmentErrors.join('\n');
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _setupMessage = 'Could not load students: $error';
        _loading = false;
      });
    }
  }

  String _dateLabel(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  Future<void> _chooseDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (selected == null || !mounted) return;
    final savedAttendance = await LocalDatabase.instance.getAttendanceForDate(
      date: selected,
    );
    if (!mounted) return;
    setState(() {
      _date = selected;
      for (final student in _students) {
        final studentId = student['id'] as int;
        _present[studentId] = savedAttendance[studentId] ?? false;
      }
    });
  }

  Future<void> _captureAndRecognize({
    ImageSource source = ImageSource.camera,
  }) async {
    if (!_faceRecognitionSupported || _scanning || _students.isEmpty) return;

    setState(() => _scanning = true);
    try {
      final photo = await _imagePicker.pickImage(
        source: source,
        preferredCameraDevice: CameraDevice.rear,
        imageQuality: 95,
        maxWidth: 2400,
      );
      if (photo == null) return;

      final scan = await FaceRecognitionService.instance
          .identifyStudentsInPhoto(photo.path);
      if (!mounted) return;

      final matchedIds = scan.studentIds
          .map(int.tryParse)
          .whereType<int>()
          .toSet();
      final matchedStudents = _students
          .where((student) => matchedIds.contains(student['id'] as int))
          .toList();
      if (matchedStudents.isEmpty) {
        final message = scan.detectedFaceCount == 0
            ? 'No face was detected. Use a clear, closer photo with faces visible.'
            : 'Detected ${scan.detectedFaceCount} face(s), but none matched. Reopen attendance to enroll student photos, then try again.';
        AppToast.show(context, message, type: ToastType.error);
        return;
      }

      final attendanceByStudent = <int, bool>{
        for (final student in _students)
          student['id'] as int: matchedIds.contains(student['id'] as int),
      };
      await LocalDatabase.instance.saveAttendanceForDate(
        date: _date,
        attendanceByStudent: attendanceByStudent,
      );
      if (!mounted) return;

      setState(() {
        _present
          ..clear()
          ..addAll(attendanceByStudent);
      });

      final names = matchedStudents
          .map((student) => student['name'].toString())
          .join(', ');
      final absentCount = _students.length - matchedStudents.length;
      final message = 'Present: $names. Marked $absentCount absent.';
      AppToast.show(context, message);
    } catch (error) {
      if (!mounted) return;
      AppToast.show(
        context,
        'Could not recognize the photo: $error',
        type: ToastType.error,
      );
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _setStudentAttendance(int studentId, bool isPresent) async {
    final previousValue = _present[studentId] ?? false;
    setState(() => _present[studentId] = isPresent);
    try {
      await LocalDatabase.instance.recordAttendance(
        studentId: studentId,
        date: _date,
        status: isPresent ? 'present' : 'absent',
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _present[studentId] = previousValue);
      AppToast.show(
        context,
        'Could not update attendance: $error',
        type: ToastType.error,
      );
    }
  }

  Future<void> _save() async {
    if (_students.isEmpty) return;
    setState(() => _saving = true);
    try {
      await LocalDatabase.instance.saveAttendanceForDate(
        date: _date,
        attendanceByStudent: _present,
      );
      if (mounted) {
        AppToast.show(context, 'Attendance saved for ${_dateLabel(_date)}.');
      }
    } catch (error) {
      if (mounted) {
        AppToast.show(
          context,
          'Could not save attendance: $error',
          type: ToastType.error,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final studentsByDivision = <String, List<Map<String, Object?>>>{};
    for (final student in _students) {
      final division = (student['division'] ?? 'Unassigned').toString();
      studentsByDivision.putIfAbsent(division, () => []).add(student);
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Take Attendance')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _students.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.people_outline, size: 48),
                    const SizedBox(height: 12),
                    const Text('Register students before taking attendance.'),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => Navigator.of(context)
                          .push(
                            MaterialPageRoute<void>(
                              builder: (_) => const StudentRegistrationScreen(),
                            ),
                          )
                          .then((_) => _loadStudents()),
                      child: const Text('Register Student'),
                    ),
                  ],
                ),
              ),
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Card(
                    child: ListTile(
                      leading: const Icon(Icons.calendar_month),
                      title: const Text('Attendance date'),
                      subtitle: Text(_dateLabel(_date)),
                      trailing: TextButton(
                        onPressed: _chooseDate,
                        child: const Text('Change'),
                      ),
                    ),
                  ),
                ),
                if (_setupMessage != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                    child: Card(
                      color: const Color(0xFFFFF4DF),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          children: [
                            const Icon(Icons.info_outline),
                            const SizedBox(width: 10),
                            Expanded(child: Text(_setupMessage!)),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (_faceRecognitionSupported)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FilledButton.icon(
                          onPressed: _scanning || _enrolledFaceCount == 0
                              ? null
                              : () => _captureAndRecognize(),
                          icon: _scanning
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.camera_alt_outlined),
                          label: Text(
                            _scanning
                                ? 'Recognizing students…'
                                : 'Capture classroom photo',
                          ),
                        ),
                        const SizedBox(height: 4),
                        OutlinedButton.icon(
                          onPressed: _scanning || _enrolledFaceCount == 0
                              ? null
                              : () => _captureAndRecognize(
                                  source: ImageSource.gallery,
                                ),
                          icon: const Icon(Icons.photo_library_outlined),
                          label: const Text('Choose group photo'),
                        ),
                      ],
                    ),
                  ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Take or choose one classroom photo. Every recognized '
                      'registered student is marked present automatically. '
                      'You can also adjust the list manually.',
                      style: TextStyle(color: Colors.black54),
                    ),
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    children: [
                      for (final group in studentsByDivision.entries)
                        Card(
                          margin: const EdgeInsets.only(bottom: 12),
                          elevation: 1,
                          color: Theme.of(context).colorScheme.surface,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(
                              color: Theme.of(context)
                                  .colorScheme
                                  .outlineVariant,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: ExpansionTile(
                            initiallyExpanded: true,
                            tilePadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                            ),
                            childrenPadding: const EdgeInsets.only(bottom: 8),
                            leading: const CircleAvatar(
                              backgroundColor: Color(0xFFE4F5F2),
                              child: Icon(
                                Icons.groups_outlined,
                                color: Color(0xFF0E9F91),
                              ),
                            ),
                            title: Text(
                              'Division ${group.key}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFE4F5F2),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                    '${group.value.length}',
                                    style: const TextStyle(
                                      color: Color(0xFF0E756B),
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                const Icon(Icons.expand_more),
                              ],
                            ),
                            children: group.value.map((student) {
                              final id = student['id'] as int;
                              final photoPath =
                                  student['photo_path'] as String?;
                              final hasPhoto =
                                  photoPath != null &&
                                  File(photoPath).existsSync();
                              return CheckboxListTile(
                                value: _present[id] ?? false,
                                onChanged: (value) {
                                  if (value != null) {
                                    _setStudentAttendance(id, value);
                                  }
                                },
                                title: Text(student['name'].toString()),
                                subtitle: Text(
                                  'Roll number: ${student['student_number']}',
                                ),
                                secondary: CircleAvatar(
                                  backgroundImage: hasPhoto
                                      ? FileImage(File(photoPath))
                                      : null,
                                  child: hasPhoto
                                      ? null
                                      : const Icon(Icons.person_outline),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                    ],
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _saving ? null : _save,
                        icon: const Icon(Icons.save_outlined),
                        label: Text(
                          _saving
                              ? 'Saving…'
                              : 'Save Attendance (${_students.length})',
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
