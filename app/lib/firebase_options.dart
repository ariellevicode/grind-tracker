import 'dart:io';

import 'package:firebase_core/firebase_core.dart';

/// Your Firebase project's settings, one set per platform (project
/// grind-tracker-ed299). These name the project; they are not passwords.
/// The rules in firestore.rules keep each account's data to itself.
/// To run without sync, make firebaseOptionsForThisDevice return null.
const FirebaseOptions androidOptions = FirebaseOptions(
  apiKey: 'AIzaSyDd_YI91CTMxiIwawY6hAN8bRPyTJmiy8Y',
  appId: '1:789599177130:android:fe10c73795da02684e03d3',
  messagingSenderId: '789599177130',
  projectId: 'grind-tracker-ed299',
  storageBucket: 'grind-tracker-ed299.firebasestorage.app',
);

/// Windows uses the web app's settings ("laptop" in the Firebase console).
const FirebaseOptions windowsOptions = FirebaseOptions(
  apiKey: 'AIzaSyAHC9Kuuu7rEZQMNWaj2SyuDOIdBOScj8E',
  appId: '1:789599177130:web:d87bc6ff1f58c6944e03d3',
  messagingSenderId: '789599177130',
  projectId: 'grind-tracker-ed299',
  authDomain: 'grind-tracker-ed299.firebaseapp.com',
  storageBucket: 'grind-tracker-ed299.firebasestorage.app',
);

FirebaseOptions? firebaseOptionsForThisDevice() {
  if (Platform.isAndroid) return androidOptions;
  if (Platform.isWindows) return windowsOptions;
  return null; // no Firebase on other platforms (used for testing only)
}
