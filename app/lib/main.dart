import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'app_controller.dart';
import 'data/store.dart';
import 'platform/idle.dart';
import 'ui/home.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dir = await getApplicationSupportDirectory();
  final controller = AppController(
    store: FileStore(
      File('${dir.path}${Platform.pathSeparator}grind_data.json'),
    ),
    idle: platformIdleSource(),
    device: Platform.isWindows ? 'laptop' : Platform.operatingSystem,
  );
  await controller.init();
  controller.startTicking();
  runApp(GrindApp(controller: controller));
}
