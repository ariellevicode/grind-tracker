import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:grind_core/grind_core.dart';

import 'docs.dart';
import 'models.dart';

/// Where the data lives: one local JSON file (no account), or Firestore
/// with that file kept as a local copy.
abstract class Store {
  Future<TrackerData?> load();

  /// [ledger] lets a synced store cache the finished days.
  Future<void> save(TrackerData data, {Ledger? ledger});

  /// Data changed on another device. Empty for local-only stores.
  Stream<TrackerData> get remoteChanges => const Stream.empty();

  /// Last sync problem, for the app to show; null when all is well.
  String? get syncError => null;

  Future<void> close() async {}
}

/// One JSON file, written to a temporary file first and then renamed over
/// the old one, so a crash mid-write never leaves a half-written file.
class FileStore extends Store {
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

  /// Finishes once every write so far is on disk.
  Future<void> flush() => _pending;

  @override
  Future<void> save(TrackerData data, {Ledger? ledger}) {
    final text = const JsonEncoder.withIndent(' ').convert(data.toJson());
    // Writes run one after another, in order.
    // A failed write must not block the ones after it.
    _pending = _pending.catchError((Object _) {}).then((_) async {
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
class MemoryStore extends Store {
  Map<String, dynamic>? saved;
  int saves = 0;

  @override
  Future<TrackerData?> load() async =>
      saved == null ? null : TrackerData.fromJson(saved!);

  @override
  Future<void> save(TrackerData data, {Ledger? ledger}) async {
    saves++;
    // Round-trip through JSON text, like the file does.
    saved = jsonDecode(jsonEncode(data.toJson())) as Map<String, dynamic>;
  }
}

/// The cloud side: every document under the user's folder.
abstract class RemoteDocs {
  /// The full set of documents, now and after every change (local writes
  /// show up straight away, also offline).
  Stream<Docs> watch();

  /// Writes the changes; null deletes the document. May finish late or never
  /// while offline, so callers don't wait for it.
  Future<void> write(Map<String, Map<String, dynamic>?> changes);
}

/// Keeps the data in Firestore (through [remote]) and a copy on the device
/// in [local]. On the first sign-in, data already on this device is moved up
/// to an empty account.
class SyncStore extends Store {
  final RemoteDocs remote;
  final FileStore local;

  /// Who this device's local copy belongs to; written after the first sync.
  final File accountFile;
  final String uid;

  SyncStore({
    required this.remote,
    required this.local,
    required this.accountFile,
    required this.uid,
  });

  Docs _known = {};
  Docs _lastSaved = {};
  IdlePrompt? _idlePrompt;
  StreamSubscription<Docs>? _sub;
  final _changes = StreamController<TrackerData>.broadcast();
  String? _error;

  @override
  Stream<TrackerData> get remoteChanges => _changes.stream;

  @override
  String? get syncError => _error;

  @override
  Future<TrackerData?> load() async {
    final first = Completer<Docs>();
    _sub = remote.watch().listen(
      (docs) {
        _known = docs;
        if (!first.isCompleted) {
          first.complete(docs);
          return;
        }
        // Our own writes come back too; only pass on real changes.
        if (!hasData(docs) || deepEquals(docs, _lastSaved)) return;
        _lastSaved = docs;
        final data = fromDocs(docs, idlePrompt: _idlePrompt);
        _changes.add(data);
        unawaited(local.save(data).catchError((Object _) {}));
      },
      onError: (Object e) {
        _error = 'Sync stopped: $e';
        if (!first.isCompleted) first.completeError(e);
      },
    );
    final docs = await first.future;
    final onDevice = await local.load();
    final owner = await accountFile.exists()
        ? (await accountFile.readAsString()).trim()
        : null;
    _idlePrompt = owner == uid ? onDevice?.idlePrompt : null;

    if (hasData(docs)) {
      if (onDevice != null && owner != uid) await _setAside();
      await _claim();
      _lastSaved = docs;
      final data = fromDocs(docs, idlePrompt: _idlePrompt);
      await local.save(data);
      return data;
    }
    // The account is empty. Move this device's data up, unless it was
    // already synced with another account.
    if (onDevice != null && (owner == null || owner == uid)) {
      await _claim();
      await save(onDevice);
      return onDevice;
    }
    if (onDevice != null) await _setAside();
    await _claim();
    return null;
  }

  Future<void> _claim() => accountFile.writeAsString(uid, flush: true);

  /// Keeps the old local file under another name instead of losing it.
  Future<void> _setAside() async {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    await local.file.copy('${local.file.path}.before-sync-$stamp');
  }

  @override
  Future<void> save(TrackerData data, {Ledger? ledger}) async {
    _idlePrompt = data.idlePrompt;
    var docs = toDocs(data, ledger: ledger);
    if (ledger == null) {
      // Keep cached day documents we already have.
      for (final e in _known.entries) {
        if (e.key.startsWith('days/')) docs[e.key] = e.value;
      }
    }
    final changes = diffDocs(_known, docs);
    _lastSaved = docs;
    _known = docs;
    unawaited(local.save(data).catchError((Object _) {}));
    if (changes.isEmpty) return;
    unawaited(
      remote
          .write(changes)
          .then(
            (_) => _error = null,
            onError: (Object e) => _error = 'Sync failed: $e',
          ),
    );
  }

  @override
  Future<void> close() async {
    await _sub?.cancel();
    await _changes.close();
  }
}

/// A shared in-memory "cloud" for tests: several devices can watch it.
class MemoryRemote {
  final Docs docs = {};
  final _out = StreamController<Docs>.broadcast(sync: true);
  int writes = 0;

  /// One device's connection.
  RemoteDocs connect() => _Conn(this);

  void _apply(Map<String, Map<String, dynamic>?> changes) {
    writes += changes.length;
    changes.forEach((k, v) {
      if (v == null) {
        docs.remove(k);
      } else {
        // Stored as JSON text and back, like a real database.
        docs[k] = jsonDecode(jsonEncode(v)) as Map<String, dynamic>;
      }
    });
    _out.add(_copy());
  }

  Docs _copy() => {
    for (final e in docs.entries)
      e.key: jsonDecode(jsonEncode(e.value)) as Map<String, dynamic>,
  };
}

class _Conn implements RemoteDocs {
  final MemoryRemote r;
  _Conn(this.r);

  @override
  Stream<Docs> watch() async* {
    yield r._copy();
    yield* r._out.stream;
  }

  @override
  Future<void> write(Map<String, Map<String, dynamic>?> changes) async =>
      r._apply(changes);
}
