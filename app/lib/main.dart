import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'app_controller.dart';
import 'cloud/cloud_root.dart';
import 'data/store.dart';
import 'firebase_options.dart';
import 'platform/idle.dart';
import 'ui/home.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  platformHooks = true;
  final dir = await getApplicationSupportDirectory();
  final device = Platform.isWindows
      ? 'laptop'
      : Platform.isAndroid
      ? 'phone'
      : Platform.operatingSystem;

  final options = firebaseOptionsForThisDevice();
  if (options != null) {
    await Firebase.initializeApp(options: options);
    runApp(CloudRoot(dataDir: dir, device: device));
    return;
  }

  // No Firebase project yet: everything stays on this device.
  final controller = AppController(
    store: FileStore(
      File('${dir.path}${Platform.pathSeparator}grind_data.json'),
    ),
    idle: platformIdleSource(),
    device: device,
  );
  await controller.init();
  controller.startTicking();
  runApp(GrindApp(controller: controller));
}
