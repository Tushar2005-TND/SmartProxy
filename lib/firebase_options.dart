import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Firebase configuration for the Android app registered in the Firebase
/// project `smartattendance-f7a79`.
///
/// Run `flutterfire configure` to add generated configuration for any other
/// platform you plan to support.
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      throw UnsupportedError(
        'Firebase is configured for Android. Run flutterfire configure for web.',
      );
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      default:
        throw UnsupportedError(
          'Firebase is configured for Android. Run flutterfire configure '
          'for ${defaultTargetPlatform.name}.',
        );
    }
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyDWhXvQ9Zcrqv8wjllhXBZMhGQipP67hIo',
    appId: '1:802994604174:android:07e903e58484fcef9ea1df',
    messagingSenderId: '802994604174',
    projectId: 'smartattendance-f7a79',
    storageBucket: 'smartattendance-f7a79.firebasestorage.app',
  );
}
