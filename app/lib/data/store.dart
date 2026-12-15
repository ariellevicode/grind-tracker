import 'dart:convert';
import 'dart:io';

import 'models.dart';

/// Where the data lives. Phase 2 keeps it in one local JSON file; phase 3
/// adds Firestore behind the same interface.
abstract class Store {
  Future<TrackerData?> load();
  Future<void> save(TrackerData data);
}

/// One JSON file, written to a temporary file first and then renamed over
/// the old one, so a crash mid-write never leaves a half-written file.
class FileStore implements Store {
  final File file;
  FileStore(this.file);

  Future<void> _pending = Future.value();

  @override
  Future<TrackerData?> load() async {
    if (!await file.exists()) return null;
    final text = await file.readAsString();
    if (text.trim().isEmpty) return null;
    return TrackerData.fromJson(jsonDecode(text) as Map<String, dynamic>);
  }

  @override
  Future<void> save(TrackerData data) {
    final text = const JsonEncoder.withIndent(' ').convert(data.toJson());
    // Writes run one after another, in order.
    _pending = _pending.then((_) async {
      await file.parent.create(recursive: true);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(text, flush: true);
      if (await file.exists()) {
        await file.copy('${file.path}.bak');
      }
      await tmp.rename(file.path);
    });
    return _pending;
  }
}

/// For tests.
class MemoryStore implements Store {
  Map<String, dynamic>? saved;
  int saves = 0;

  @override
  Future<TrackerData?> load() async =>
      saved == null ? null : TrackerData.fromJson(saved!);

  @override
  Future<void> save(TrackerData data) async {
    saves++;
    // Round-trip through JSON text, like the file does.
    saved = jsonDecode(jsonEncode(data.toJson())) as Map<String, dynamic>;
  }
}
