import 'dart:io';

import 'package:face_verification/face_verification.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:path/path.dart' as path;

import 'local_database.dart';

class FaceRecognitionScanResult {
  const FaceRecognitionScanResult({
    required this.studentIds,
    required this.detectedFaceCount,
  });

  final List<String> studentIds;
  final int detectedFaceCount;
}

/// Owns local face enrollment and matching for this device.
/// Firebase synchronizes the source photo; face references remain local.
class FaceRecognitionService {
  FaceRecognitionService._();

  static final FaceRecognitionService instance = FaceRecognitionService._();

  Future<void>? _initialization;

  String? get _userPrefix {
    if (!LocalDatabase.cloudSyncEnabled) return null;
    final user = FirebaseAuth.instance.currentUser;
    return user == null ? null : '${user.uid}::';
  }

  String _scopedStudentId(String studentId) => '${_userPrefix ?? ''}$studentId';

  bool get isSupported => Platform.isAndroid || Platform.isIOS;

  /// Initializes the face model/database once. Failed initialization can retry.
  Future<void> initialize() async {
    final pending = _initialization ??= FaceVerification.instance.init();
    try {
      await pending;
    } catch (_) {
      if (identical(_initialization, pending)) _initialization = null;
      rethrow;
    }
  }

  /// Enrolls one student's local image. A versioned unique filename is used
  /// as the enrollment image ID, so changed cloud photos trigger re-enrollment.
  Future<void> enrollStudent({
    required String studentId,
    required String photoPath,
    required String name,
  }) async {
    if (!isSupported) {
      throw UnsupportedError(
        'Face recognition is available on Android and iOS.',
      );
    }
    final photo = File(photoPath);
    if (!await photo.exists()) {
      throw FileSystemException('Student face photo was not found', photoPath);
    }
    if (await photo.length() == 0) {
      throw FileSystemException('Student face photo is empty', photoPath);
    }

    await initialize();
    final imageId = path.basename(photoPath);
    final scopedId = _scopedStudentId(studentId);
    final alreadyEnrolled = await FaceVerification.instance
        .isFaceRegisteredWithImageId(scopedId, imageId);
    if (alreadyEnrolled) return;

    // Keep old reference images if the new photo cannot be processed. Once
    // registration succeeds, remove the outdated templates for this student.
    final oldFaces = await FaceVerification.instance.getFacesForUser(scopedId);
    await FaceVerification.instance.registerFromImagePath(
      id: scopedId,
      imagePath: photoPath,
      imageId: imageId,
      name: name,
      replace: true,
    );

    final enrolled = await FaceVerification.instance
        .isFaceRegisteredWithImageId(scopedId, imageId);
    if (!enrolled) {
      throw StateError('The face model did not save this student enrollment.');
    }
    for (final oldFace in oldFaces) {
      if (oldFace.imageId != imageId) {
        await FaceVerification.instance.deleteFaceRecord(
          scopedId,
          oldFace.imageId,
        );
      }
    }
  }

  Future<void> removeStudent(String studentId) async {
    await initialize();
    await FaceVerification.instance.deleteUserFaces(
      _scopedStudentId(studentId),
    );
  }

  /// Removes templates for students no longer present in the local database.
  /// Cloud sync used to replace student rows on every launch, changing their
  /// SQLite IDs while leaving these locally stored face templates behind.
  Future<void> removeEnrollmentsForMissingStudents(
    Set<String> studentIds,
  ) async {
    await initialize();
    final prefix = _userPrefix;
    final retainedFaceIds = studentIds.map(_scopedStudentId).toSet();
    final registeredFaceIds = await FaceVerification.instance
        .getAllRegisteredUsers();

    for (final faceId in registeredFaceIds) {
      final belongsToCurrentScope = prefix == null
          ? !faceId.contains('::')
          : faceId.startsWith(prefix);
      if (belongsToCurrentScope && !retainedFaceIds.contains(faceId)) {
        await FaceVerification.instance.deleteUserFaces(faceId);
      }
    }
  }

  /// Returns local student IDs and the number of faces detected in the image.
  Future<FaceRecognitionScanResult> identifyStudentsInPhoto(
    String photoPath,
  ) async {
    if (!isSupported) {
      throw UnsupportedError(
        'Face recognition is available on Android and iOS.',
      );
    }
    final photo = File(photoPath);
    if (!await photo.exists()) {
      throw FileSystemException('Capture photo was not found', photoPath);
    }
    if (await photo.length() == 0) {
      throw FileSystemException('Capture photo is empty', photoPath);
    }

    await initialize();
    final scan = await FaceVerification.instance
        .identifyAllUsersFromImagePathWithBoundingBoxes(
          imagePath: photoPath,
          threshold: 0.60,
        );
    final prefix = _userPrefix;
    final ids = prefix == null
        ? scan.userIds.where((studentId) => !studentId.contains('::')).toList()
        : scan.userIds
              .where((studentId) => studentId.startsWith(prefix))
              .map((studentId) => studentId.substring(prefix.length))
              .toList();
    return FaceRecognitionScanResult(
      studentIds: ids,
      detectedFaceCount: scan.detectedFaceCount,
    );
  }
}
