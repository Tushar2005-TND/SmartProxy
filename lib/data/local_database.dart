import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;
import 'package:sqflite/sqflite.dart';

class LocalDatabase {
  LocalDatabase._();

  static final LocalDatabase instance = LocalDatabase._();
  Database? _database;
  String? _databaseKey;
  static bool cloudSyncEnabled = false;

  CollectionReference<Map<String, dynamic>>? get _cloudStudents {
    if (!cloudSyncEnabled) return null;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return null;
    return FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .collection('students');
  }

  String _documentId(String value) =>
      base64Url.encode(utf8.encode(value)).replaceAll('=', '');

  String _photoContentType(String filePath) {
    switch (extension(filePath).toLowerCase()) {
      case '.png':
        return 'image/png';
      case '.webp':
        return 'image/webp';
      case '.gif':
        return 'image/gif';
      default:
        return 'image/jpeg';
    }
  }

  Future<String?> _downloadStudentPhoto(
    String storagePath,
    String studentNumber,
  ) async {
    final bytes = await FirebaseStorage.instance
        .ref()
        .child(storagePath)
        .getData(5 * 1024 * 1024);
    if (bytes == null || bytes.isEmpty) return null;

    final documents = await getApplicationDocumentsDirectory();
    final directory = Directory(join(documents.path, 'student_photos'));
    await directory.create(recursive: true);
    final fileExtension = extension(storagePath).isEmpty
        ? '.jpg'
        : extension(storagePath).toLowerCase();
    final uniqueName =
        'cloud_${_documentId(studentNumber)}_${_documentId(storagePath)}$fileExtension';
    final target = File(join(directory.path, uniqueName));
    await target.writeAsBytes(bytes, flush: true);
    return target.path;
  }

  Future<void> _syncStudent(Map<String, Object?> student) async {
    if (!cloudSyncEnabled) return;
    try {
      final collection = _cloudStudents;
      final user = FirebaseAuth.instance.currentUser;
      if (collection == null || user == null) {
        debugPrint('Firestore sync skipped: no signed-in Firebase user.');
        return;
      }

      final number = student['student_number'].toString();
      final studentRef = collection.doc(_documentId(number));
      final existing = await studentRef.get();
      final previousStoragePath = existing
          .data()?['photoStoragePath']
          ?.toString();
      final localStoragePath = student['photo_storage_path']?.toString();
      var storagePath = localStoragePath ?? previousStoragePath;
      String? uploadedStoragePath;
      final localPhotoPath = student['photo_path']?.toString();

      if (Platform.isAndroid &&
          (localStoragePath == null || localStoragePath.isEmpty) &&
          localPhotoPath != null &&
          await File(localPhotoPath).exists()) {
        final fileExtension = extension(localPhotoPath).isEmpty
            ? '.jpg'
            : extension(localPhotoPath);
        final newStoragePath =
            'users/${user.uid}/students/${_documentId(number)}/face_${DateTime.now().microsecondsSinceEpoch}$fileExtension';
        try {
          final photoRef = FirebaseStorage.instance.ref().child(newStoragePath);
          await photoRef.putFile(
            File(localPhotoPath),
            SettableMetadata(contentType: _photoContentType(localPhotoPath)),
          );
          uploadedStoragePath = photoRef.fullPath;
          storagePath = uploadedStoragePath;
        } catch (error) {
          debugPrint('Student face photo upload failed: $error');
        }
      }

      await studentRef.set({
        'name': student['name'],
        'studentNumber': number,
        'division': student['division'] ?? 'Unassigned',
        'createdAt': student['created_at'],
        'updatedAt': FieldValue.serverTimestamp(),
        'photoStoragePath': ?storagePath,
      }, SetOptions(merge: true));

      if (uploadedStoragePath != null) {
        final db = await database;
        await db.update(
          'students',
          {'photo_storage_path': uploadedStoragePath},
          where: 'student_number = ?',
          whereArgs: [number],
        );
        if (previousStoragePath != null &&
            previousStoragePath != uploadedStoragePath) {
          try {
            await FirebaseStorage.instance
                .ref()
                .child(previousStoragePath)
                .delete();
          } catch (error) {
            debugPrint('Old student face photo cleanup failed: $error');
          }
        }
      } else if (localStoragePath != null) {
        await (await database).update(
          'students',
          {'photo_storage_path': localStoragePath},
          where: 'student_number = ?',
          whereArgs: [number],
        );
      }
    } catch (error) {
      debugPrint('Firestore sync failed: $error');
      // Local storage remains usable when Firebase is unavailable.
    }
  }

  Future<void> _syncAttendance({
    required String studentNumber,
    required String name,
    required String division,
    required String day,
    required String status,
    DateTime? markedAt,
  }) async {
    if (!cloudSyncEnabled) return;
    try {
      final collection = _cloudStudents;
      if (collection == null) {
        debugPrint('Firestore sync skipped: no signed-in Firebase user.');
        return;
      }
      final attendanceData = <String, Object?>{
        'studentNumber': studentNumber,
        'studentName': name,
        'division': division,
        'date': day,
        'status': status,
        if (markedAt != null)
          'markedAt': Timestamp.fromDate(markedAt.toUtc()),
        'updatedAt': FieldValue.serverTimestamp(),
      };
      await collection
          .doc(_documentId(studentNumber))
          .collection('attendance')
          .doc(day)
          .set(attendanceData, SetOptions(merge: true));
    } catch (error) {
      debugPrint('Firestore sync failed: $error');
      // Local storage remains usable when Firebase is unavailable.
    }
  }

  /// Uploads local records belonging to the currently signed-in account.
  Future<void> syncExistingDataToCloud() async {
    try {
      if (!cloudSyncEnabled || FirebaseAuth.instance.currentUser == null) {
        return;
      }
      final students = await getStudents();
      for (final student in students) {
        await _syncStudent(student);
      }
      for (final row in await getAttendance()) {
        await _syncAttendance(
          studentNumber: row['student_number'].toString(),
          name: row['name'].toString(),
          division: (row['division'] ?? 'Unassigned').toString(),
          day: row['date'].toString(),
          status: row['status'].toString(),
          markedAt: DateTime.tryParse(row['marked_at']?.toString() ?? ''),
        );
      }
    } catch (error) {
      debugPrint('Firestore initial sync failed: $error');
    }
  }

  /// Downloads this account's Firestore students and attendance to its local DB.
  Future<void> syncCloudDataToLocal() async {
    final collection = _cloudStudents;
    if (collection == null) return;
    final db = await database;
    final studentDocuments = await collection.get();
    for (final document in studentDocuments.docs) {
      final cloudStudent = document.data();
      final studentNumber = cloudStudent['studentNumber']?.toString();
      if (studentNumber == null || studentNumber.isEmpty) continue;
      final cloudAttendance = await document.reference
          .collection('attendance')
          .get();
      final createdAtValue = cloudStudent['createdAt'];
      final createdAt = createdAtValue is Timestamp
          ? createdAtValue.toDate().toIso8601String()
          : createdAtValue?.toString() ?? DateTime.now().toIso8601String();

      final existing = await db.query(
        'students',
        columns: ['photo_path', 'photo_storage_path'],
        where: 'student_number = ?',
        whereArgs: [studentNumber],
        limit: 1,
      );
      var photoPath = existing.isEmpty
          ? null
          : existing.first['photo_path'] as String?;
      var localStoragePath = existing.isEmpty
          ? null
          : existing.first['photo_storage_path'] as String?;
      final cloudStoragePath = cloudStudent['photoStoragePath']?.toString();

      if (Platform.isAndroid &&
          cloudStoragePath != null &&
          (cloudStoragePath != localStoragePath ||
              photoPath == null ||
              !await File(photoPath).exists() ||
              basename(photoPath).startsWith('cloud__'))) {
        try {
          final downloadedPath = await _downloadStudentPhoto(
            cloudStoragePath,
            studentNumber,
          );
          if (downloadedPath != null) {
            photoPath = downloadedPath;
            localStoragePath = cloudStoragePath;
          }
        } catch (error) {
          debugPrint('Student face photo download failed: $error');
        }
      }

      // Keep the local primary key stable because attendance rows and face
      // templates use it as the student's device-local identifier.
      await db.transaction((transaction) async {
        final studentValues = <String, Object?>{
          'name': cloudStudent['name']?.toString() ?? '',
          'student_number': studentNumber,
          'created_at': createdAt,
          'photo_path': photoPath,
          'photo_storage_path': localStoragePath,
          'division': cloudStudent['division']?.toString() ?? 'Unassigned',
        };
        final localRows = await transaction.query(
          'students',
          columns: ['id'],
          where: 'student_number = ?',
          whereArgs: [studentNumber],
          limit: 1,
        );
        late final int studentId;
        if (localRows.isEmpty) {
          studentId = await transaction.insert('students', studentValues);
        } else {
          studentId = localRows.first['id'] as int;
          await transaction.update(
            'students',
            studentValues,
            where: 'id = ?',
            whereArgs: [studentId],
          );
        }

        final batch = transaction.batch();
        for (final attendanceDocument in cloudAttendance.docs) {
          final cloudRecord = attendanceDocument.data();
          final day =
              cloudRecord['date']?.toString() ?? attendanceDocument.id;
          final cloudMarkedAt = cloudRecord['markedAt'];
          DateTime? parsedCloudMarkedAt;
          if (cloudMarkedAt is Timestamp) {
            parsedCloudMarkedAt = cloudMarkedAt.toDate();
          } else if (cloudMarkedAt is DateTime) {
            parsedCloudMarkedAt = cloudMarkedAt;
          } else if (cloudMarkedAt is String) {
            parsedCloudMarkedAt = DateTime.tryParse(cloudMarkedAt);
          }
          var markedAt = parsedCloudMarkedAt?.toUtc().toIso8601String();
          if (markedAt == null) {
            final localAttendance = await transaction.query(
              'attendance',
              columns: ['marked_at'],
              where: 'student_id = ? AND date = ?',
              whereArgs: [studentId, day],
              limit: 1,
            );
            if (localAttendance.isNotEmpty) {
              markedAt = localAttendance.first['marked_at'] as String?;
            }
          }
          batch.insert('attendance', {
            'student_id': studentId,
            'date': day,
            'status': cloudRecord['status']?.toString() ?? 'present',
            'marked_at': markedAt,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
        await batch.commit(noResult: true);
      });
    }
  }

  /// Imports the old single-user DB when its anonymous account is linked.
  Future<void> migrateLegacyDataToAccount(String userId) async {
    final directory = await getDatabasesPath();
    final accountPath = join(directory, 'smart_attendance_$userId.db');
    if (await File(accountPath).exists()) return;
    final legacyPath = join(directory, 'smart_attendance.db');
    if (!await File(legacyPath).exists()) return;
    final legacy = await openDatabase(legacyPath, readOnly: true);
    try {
      final legacyStudents = await legacy.query('students');
      final legacyAttendance = await legacy.query('attendance');
      final target = await database;
      await target.transaction((transaction) async {
        final batch = transaction.batch();
        for (final student in legacyStudents) {
          batch.insert(
            'students',
            student,
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
        for (final row in legacyAttendance) {
          batch.insert(
            'attendance',
            row,
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
        await batch.commit(noResult: true);
      });
    } finally {
      await legacy.close();
    }
  }

  Future<Database> get database async {
    final userId = cloudSyncEnabled
        ? FirebaseAuth.instance.currentUser?.uid
        : null;
    final databaseKey = userId ?? 'local';
    if (_database != null && _databaseKey == databaseKey) return _database!;
    await _database?.close();
    _database = null;

    if (!kIsWeb &&
        (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      ffi.sqfliteFfiInit();
      databaseFactory = ffi.databaseFactoryFfi;
    }

    final databaseName = userId == null
        ? 'smart_attendance.db'
        : 'smart_attendance_$userId.db';
    final path = join(await getDatabasesPath(), databaseName);

    _database = await openDatabase(
      path,
      version: 5,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE students (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            student_number TEXT NOT NULL UNIQUE,
            created_at TEXT NOT NULL,
            photo_path TEXT,
            photo_storage_path TEXT,
            division TEXT NOT NULL DEFAULT 'Unassigned'
          )
        ''');

        await db.execute('''
          CREATE TABLE attendance (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            student_id INTEGER NOT NULL,
            date TEXT NOT NULL,
            status TEXT NOT NULL,
            marked_at TEXT,
            FOREIGN KEY (student_id) REFERENCES students (id)
              ON DELETE CASCADE,
            UNIQUE (student_id, date)
          )
        ''');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute('ALTER TABLE students ADD COLUMN photo_path TEXT');
        }
        if (oldVersion < 3) {
          await db.execute(
            "ALTER TABLE students ADD COLUMN division TEXT NOT NULL DEFAULT 'Unassigned'",
          );
        }
        if (oldVersion < 4) {
          await db.execute(
            'ALTER TABLE students ADD COLUMN photo_storage_path TEXT',
          );
        }
        if (oldVersion < 5) {
          await db.execute('ALTER TABLE attendance ADD COLUMN marked_at TEXT');
        }
      },
    );

    _databaseKey = databaseKey;
    return _database!;
  }

  Future<int> addStudent({
    required String name,
    required String studentNumber,
    String? photoPath,
    String division = 'Unassigned',
  }) async {
    final db = await database;

    final row = <String, Object?>{
      'name': name.trim(),
      'student_number': studentNumber.trim(),
      'created_at': DateTime.now().toIso8601String(),
      'photo_path': photoPath,
      'photo_storage_path': null,
      'division': division.trim().isEmpty ? 'Unassigned' : division.trim(),
    };
    final id = await db.insert('students', row);
    await _syncStudent(row);
    return id;
  }

  Future<List<Map<String, Object?>>> getStudents() async {
    final db = await database;

    return db.query(
      'students',
      orderBy: 'division COLLATE NOCASE, CAST(student_number AS INTEGER), student_number COLLATE NOCASE',
    );
  }

  Future<int> updateStudent({
    required int id,
    required String name,
    required String studentNumber,
    required String division,
    String? photoPath,
  }) async {
    final db = await database;
    final changed = await db.update(
      'students',
      {
        'name': name.trim(),
        'student_number': studentNumber.trim(),
        'division': division.trim().isEmpty ? 'Unassigned' : division.trim(),
        'photo_path': ?photoPath,
        if (photoPath != null) 'photo_storage_path': null,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
    if (changed > 0) {
      final rows = await db.query('students', where: 'id = ?', whereArgs: [id]);
      if (rows.isNotEmpty) await _syncStudent(rows.first);
    }
    return changed;
  }

  Future<int> deleteStudent(int id) async {
    final db = await database;
    final rows = await db.query('students', where: 'id = ?', whereArgs: [id]);
    final deleted = await db.delete(
      'students',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (deleted > 0 && rows.isNotEmpty) {
      try {
        final collection = _cloudStudents;
        if (collection != null) {
          final number = rows.first['student_number'].toString();
          final studentRef = collection.doc(_documentId(number));
          final studentSnapshot = await studentRef.get();
          final storagePath = studentSnapshot
              .data()?['photoStoragePath']
              ?.toString();
          if (storagePath != null) {
            try {
              await FirebaseStorage.instance.ref().child(storagePath).delete();
            } catch (error) {
              debugPrint('Student face photo cleanup failed: $error');
            }
          }
          final attendance = await studentRef.collection('attendance').get();
          final batch = FirebaseFirestore.instance.batch();
          for (final doc in attendance.docs) {
            batch.delete(doc.reference);
          }
          batch.delete(studentRef);
          await batch.commit();
        }
      } catch (_) {
        // Local deletion is not rolled back when cloud access fails.
      }
    }
    return deleted;
  }

  Future<int> recordAttendance({
    required int studentId,
    required DateTime date,
    String status = 'present',
  }) async {
    final db = await database;
    final day = date.toIso8601String().substring(0, 10);
    final markedAt = DateTime.now().toUtc();

    final rows = await db.query(
      'students',
      where: 'id = ?',
      whereArgs: [studentId],
    );
    final inserted = await db.insert('attendance', {
      'student_id': studentId,
      'date': day,
      'status': status,
      'marked_at': markedAt.toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    if (rows.isNotEmpty) {
      await _syncAttendance(
        studentNumber: rows.first['student_number'].toString(),
        name: rows.first['name'].toString(),
        division: (rows.first['division'] ?? 'Unassigned').toString(),
        day: day,
        status: status,
        markedAt: markedAt,
      );
    }
    return inserted;
  }

  Future<void> saveAttendanceForDate({
    required DateTime date,
    required Map<int, bool> attendanceByStudent,
  }) async {
    final db = await database;
    final day = date.toIso8601String().substring(0, 10);
    final markedAt = DateTime.now().toUtc();
    final markedAtValue = markedAt.toIso8601String();

    await db.transaction((transaction) async {
      final batch = transaction.batch();
      for (final entry in attendanceByStudent.entries) {
        batch.insert('attendance', {
          'student_id': entry.key,
          'date': day,
          'status': entry.value ? 'present' : 'absent',
          'marked_at': markedAtValue,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await batch.commit(noResult: true);
    });

    final students = await db.query('students');
    final studentsById = {
      for (final student in students) student['id'] as int: student,
    };
    for (final entry in attendanceByStudent.entries) {
      final student = studentsById[entry.key];
      if (student == null) continue;
      await _syncAttendance(
        studentNumber: student['student_number'].toString(),
        name: student['name'].toString(),
        division: (student['division'] ?? 'Unassigned').toString(),
        day: day,
        status: entry.value ? 'present' : 'absent',
        markedAt: markedAt,
      );
    }
  }

  Future<Map<int, bool>> getAttendanceForDate({required DateTime date}) async {
    final db = await database;
    final day = date.toIso8601String().substring(0, 10);
    final rows = await db.query(
      'attendance',
      columns: ['student_id', 'status'],
      where: 'date = ?',
      whereArgs: [day],
    );

    return {
      for (final row in rows)
        row['student_id'] as int: row['status'] == 'present',
    };
  }

  Future<List<Map<String, Object?>>> getAttendance() async {
    final db = await database;

    return db.rawQuery('''
      SELECT attendance.id, attendance.student_id, students.name, students.student_number, students.division,
             attendance.date, attendance.status, attendance.marked_at
      FROM attendance
      JOIN students ON students.id = attendance.student_id
      ORDER BY attendance.date DESC, students.name COLLATE NOCASE
    ''');
  }
}
