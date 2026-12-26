import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import '../data/face_recognition_service.dart';
import '../data/local_database.dart';
import '../widgets/app_toast.dart';

class EditStudentScreen extends StatefulWidget {
  const EditStudentScreen({required this.student, super.key});

  final Map<String, Object?> student;

  @override
  State<EditStudentScreen> createState() => _EditStudentScreenState();
}

class _EditStudentScreenState extends State<EditStudentScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _numberController = TextEditingController();
  final _divisionController = TextEditingController();
  final _imagePicker = ImagePicker();
  XFile? _replacementPhoto;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _nameController.text = widget.student['name'].toString();
    _numberController.text = widget.student['student_number'].toString();
    _divisionController.text = (widget.student['division'] ?? 'Unassigned')
        .toString();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _numberController.dispose();
    _divisionController.dispose();
    super.dispose();
  }

  Future<void> _choosePhoto(ImageSource source) async {
    try {
      final photo = await _imagePicker.pickImage(
        source: source,
        imageQuality: 85,
        maxWidth: 1200,
      );
      if (photo != null && mounted) {
        setState(() => _replacementPhoto = photo);
      }
    } catch (error) {
      if (mounted) {
        AppToast.show(
          context,
          'Could not open the photo picker: $error',
          type: ToastType.error,
        );
      }
    }
  }

  Future<void> _showPhotoOptions() async {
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
                _choosePhoto(ImageSource.camera);
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () {
                Navigator.pop(sheetContext);
                _choosePhoto(ImageSource.gallery);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<String> _storePhoto(XFile photo) async {
    final documents = await getApplicationDocumentsDirectory();
    final directory = Directory(path.join(documents.path, 'student_photos'));
    await directory.create(recursive: true);
    final extension = path.extension(photo.path).isEmpty
        ? '.jpg'
        : path.extension(photo.path);
    final target = File(
      path.join(
        directory.path,
        'student_${DateTime.now().microsecondsSinceEpoch}$extension',
      ),
    );
    return (await File(photo.path).copy(target.path)).path;
  }

  Future<void> _saveChanges() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    String? replacementPath;
    var databaseUpdated = false;
    final studentId = widget.student['id'] as int;
    try {
      if (_replacementPhoto != null) {
        replacementPath = await _storePhoto(_replacementPhoto!);
      }
      await LocalDatabase.instance.updateStudent(
        id: studentId,
        name: _nameController.text,
        studentNumber: _numberController.text,
        division: _divisionController.text,
        photoPath: replacementPath,
      );
      databaseUpdated = true;

      if (replacementPath != null &&
          FaceRecognitionService.instance.isSupported) {
        try {
          await FaceRecognitionService.instance.removeStudent(
            studentId.toString(),
          );
        } catch (_) {
          // The new photo will be enrolled the next time attendance opens.
        }
      }

      final oldPhotoPath = widget.student['photo_path'] as String?;
      if (replacementPath != null && oldPhotoPath != null) {
        await _deletePhoto(oldPhotoPath);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (!databaseUpdated && replacementPath != null) {
        await _deletePhoto(replacementPath);
      }
      if (mounted) {
        setState(() => _saving = false);
        AppToast.show(
          context,
          'Could not update. Check that the roll number is unique and try again.',
          type: ToastType.error,
        );
      }
    }
  }

  Future<void> _deletePhoto(String photoPath) async {
    try {
      final photo = File(photoPath);
      if (await photo.exists()) await photo.delete();
    } catch (_) {
      // The saved student record does not depend on removing an old photo file.
    }
  }

  @override
  Widget build(BuildContext context) {
    final oldPhotoPath = widget.student['photo_path'] as String?;
    final photoPath = _replacementPhoto?.path ?? oldPhotoPath;
    final hasPhoto = photoPath != null && File(photoPath).existsSync();

    return Scaffold(
      appBar: AppBar(title: const Text('Edit Student')),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Center(
                child: Column(
                  children: [
                    CircleAvatar(
                      radius: 52,
                      backgroundColor: const Color(0xFFE4F5F2),
                      backgroundImage: hasPhoto
                          ? FileImage(File(photoPath))
                          : null,
                      child: hasPhoto
                          ? null
                          : const Icon(
                              Icons.person_outline,
                              size: 44,
                              color: Color(0xFF0E9F91),
                            ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: _saving ? null : _showPhotoOptions,
                      icon: const Icon(Icons.add_a_photo_outlined),
                      label: const Text('Change photo'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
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
                  border: OutlineInputBorder(),
                ),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Enter a division'
                    : null,
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _saving ? null : _saveChanges,
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_outlined),
                label: Text(_saving ? 'Saving…' : 'Save changes'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
