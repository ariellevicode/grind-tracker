import 'dart:io';

import 'package:firebase_core/firebase_core.dart';

/// Your Firebase project's settings, one set per platform. While they are
/// null the app runs on this device only, with no account and no sync.
const FirebaseOptions? androidOptions = null;
const FirebaseOptions? windowsOptions = null;

FirebaseOptions? firebaseOptionsForThisDevice() {
  if (Platform.isAndroid) return androidOptions;
  if (Platform.isWindows) return windowsOptions;
  return null; // no Firebase on other platforms (used for testing only)
}
