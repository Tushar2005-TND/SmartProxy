import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import '../data/face_recognition_service.dart';
import '../data/local_database.dart';
import 'edit_student_screen.dart';
import '../widgets/app_toast.dart';

class StudentRegistrationScreen extends StatefulWidget {
  const StudentRegistrationScreen({super.key});

  @override
  State<StudentRegistrationScreen> createState() =>
      _StudentRegistrationScreenState();
}

class _StudentRegistrationScreenState extends State<StudentRegistrationScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _numberController = TextEditingController();
  final _divisionController = TextEditingController();
  final _imagePicker = ImagePicker();

  List<Map<String, Object?>> _students = [];
  XFile? _selectedPhoto;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loadStudents();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _numberController.dispose();
    _divisionController.dispose();
    super.dispose();
  }

  Future<void> _loadStudents() async {
    final students = await LocalDatabase.instance.getStudents();
    if (!mounted) return;
    setState(() => _students = students);
  }

  Future<String> _storePhoto(XFile photo) async {
    final directory = await getApplicationDocumentsDirectory();
    final photoDirectory = Directory(
      path.join(directory.path, 'student_photos'),
    );
    await photoDirectory.create(recursive: true);
    final extension = path.extension(photo.path).isEmpty
        ? '.jpg'
        : path.extension(photo.path);
    final photoFile = File(
      path.join(
        photoDirectory.path,
        'student_${DateTime.now().microsecondsSinceEpoch}$extension',
      ),
    );
    return (await File(photo.path).copy(photoFile.path)).path;
  }

  Future<void> _saveStudent() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selectedPhoto == null) {
      AppToast.show(
        context,
        'Add a student photo before saving.',
        type: ToastType.error,
      );

      return;
    }

    setState(() => _saving = true);
    String? savedPhotoPath;
    try {
      savedPhotoPath = await _storePhoto(_selectedPhoto!);
      final name = _nameController.text.trim();
      final studentId = await LocalDatabase.instance.addStudent(
        name: name,
        studentNumber: _numberController.text,
        division: _divisionController.text,
        photoPath: savedPhotoPath,
      );
      String? enrollmentError;
      if (FaceRecognitionService.instance.isSupported) {
        try {
          await FaceRecognitionService.instance.enrollStudent(
            studentId: studentId.toString(),
            photoPath: savedPhotoPath,
            name: name,
          );
        } catch (error) {
          enrollmentError = error.toString();
        }
      }

      if (!mounted) return;
      _nameController.clear();
      _numberController.clear();
      _divisionController.clear();
      setState(() => _selectedPhoto = null);
      await _loadStudents();
      if (mounted) {
        AppToast.show(
          context,
          enrollmentError == null
              ? 'Student saved and face enrolled.'
              : 'Student saved, but face enrollment failed: $enrollmentError',
          type: enrollmentError == null ? ToastType.success : ToastType.error,
        );
      }
    } catch (_) {
      if (savedPhotoPath != null) await _deletePhotoFile(savedPhotoPath);
      if (mounted) {
        AppToast.show(
          context,
          'Could not save. Check that the roll number is unique and try again.',
          type: ToastType.error,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _choosePhoto(
    ImageSource source, {
    void Function(void Function())? updateDialog,
    void Function(XFile)? onSelected,
  }) async {
    try {
      final image = await _imagePicker.pickImage(
        source: source,
        imageQuality: 85,
        maxWidth: 1200,
      );
      if (image == null || !mounted) return;
      if (onSelected != null) {
        onSelected(image);
      } else {
        setState(() => _selectedPhoto = image);
      }
      updateDialog?.call(() {});
    } catch (error) {
      if (mounted) {
        AppToast.show(
          context,
          'Could not open the photo picker: ',
          type: ToastType.error,
        );
      }
    }
  }

  Future<void> _showPhotoOptions({
    void Function(void Function())? updateDialog,
    void Function(XFile)? onSelected,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo'),
              onTap: () {
                Navigator.pop(sheetContext);
                _choosePhoto(
                  ImageSource.camera,
                  updateDialog: updateDialog,
                  onSelected: onSelected,
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () {
                Navigator.pop(sheetContext);
                _choosePhoto(
                  ImageSource.gallery,
                  updateDialog: updateDialog,
                  onSelected: onSelected,
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editStudent(Map<String, Object?> student) async {
    final wasSaved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => EditStudentScreen(student: student),
      ),
    );
    if (wasSaved != true || !mounted) return;

    await _loadStudents();
    if (mounted) AppToast.show(context, 'Changes saved.');
  }

  Future<void> _deleteStudent(Map<String, Object?> student) async {
    final id = student['id'] as int;
    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete student?'),
        content: Text(
          'Delete ${student['name']}? Their attendance records will also be removed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (shouldDelete != true) return;

    try {
      await LocalDatabase.instance.deleteStudent(id);
      if (FaceRecognitionService.instance.isSupported) {
        try {
          await FaceRecognitionService.instance.removeStudent(id.toString());
        } catch (_) {
          // The database record is deleted even if local face cleanup fails.
        }
      }
      final photoPath = student['photo_path'] as String?;
      if (photoPath != null) await _deletePhotoFile(photoPath);
      await _loadStudents();
      if (mounted) {
        AppToast.show(context, 'Student deleted.');
      }
    } catch (error) {
      if (mounted) {
        AppToast.show(
          context,
          'Could not delete student: ',
          type: ToastType.error,
        );
      }
    }
  }

  Future<void> _deletePhotoFile(String photoPath) async {
    try {
      final photo = File(photoPath);
      if (await photo.exists()) await photo.delete();
    } catch (_) {
      // The student record remains valid even if an unused photo cannot be removed.
    }
  }

  Map<String, List<Map<String, Object?>>> get _studentsByDivision {
    final grouped = <String, List<Map<String, Object?>>>{};
    for (final student in _students) {
      final division = (student['division'] ?? 'Unassigned').toString();
      grouped.putIfAbsent(division, () => []).add(student);
    }
    return grouped;
  }

  @override
  Widget build(BuildContext context) {
    final groups = _studentsByDivision;
    return Scaffold(
      appBar: AppBar(title: const Text('Register Student')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Student details',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 16),
          const SizedBox(height: 16),

          Center(
            child: Column(
              children: [
                CircleAvatar(
                  radius: 48,
                  backgroundColor: const Color(0xFFE4F5F2),
                  backgroundImage: _selectedPhoto == null
                      ? null
                      : FileImage(File(_selectedPhoto!.path)),
                  child: _selectedPhoto == null
                      ? const Icon(
                          Icons.person_outline,
                          size: 42,
                          color: Color(0xFF0E9F91),
                        )
                      : null,
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _saving ? null : _showPhotoOptions,
                  icon: const Icon(Icons.add_a_photo_outlined),
                  label: Text(
                    _selectedPhoto == null
                        ? 'Add student photo'
                        : 'Change photo',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Form(
            key: _formKey,
            child: Column(
              children: [
                TextFormField(
                  controller: _nameController,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Student name',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Enter the student’s name'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _numberController,
                  decoration: const InputDecoration(
                    labelText: 'Roll number',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Enter a roll number'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _divisionController,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Division',
                    hintText: 'For example: A, B, FY-A',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Enter a division'
                      : null,
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _saving ? null : _saveStudent,
                    icon: const Icon(Icons.save_outlined),
                    label: Text(_saving ? 'Saving…' : 'Save Student'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),
          Text(
            'Student list (${_students.length})',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          if (_students.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Text('No students registered yet.'),
            )
          else
            ...groups.entries.map(
              (group) => Card(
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
                  initiallyExpanded: true,
                  tilePadding: const EdgeInsets.symmetric(horizontal: 16),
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
                    style: const TextStyle(fontWeight: FontWeight.w700),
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
                    final photoPath = student['photo_path'] as String?;
                    final hasPhoto =
                        photoPath != null && File(photoPath).existsSync();
                    return ListTile(
                      leading: CircleAvatar(
                        backgroundImage: hasPhoto
                            ? FileImage(File(photoPath))
                            : null,
                        child: hasPhoto
                            ? null
                            : const Icon(Icons.person_outline),
                      ),
                      title: Text(student['name'].toString()),
                      subtitle: Text(
                        'Roll number: ${student['student_number']}',
                      ),
                      trailing: Wrap(
                        spacing: 0,
                        children: [
                          IconButton(
                            tooltip: 'Edit student',
                            onPressed: _saving
                                ? null
                                : () => _editStudent(student),
                            icon: const Icon(Icons.edit_outlined),
                          ),
                          IconButton(
                            tooltip: 'Delete student',
                            onPressed: _saving
                                ? null
                                : () => _deleteStudent(student),
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
