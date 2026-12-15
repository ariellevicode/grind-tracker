import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../data/docs.dart';
import '../data/store.dart';

/// The user's documents in Firestore, under `users/{uid}/...`. Firestore keeps
/// its own copy on the device, so this works offline and catches up later.
class FirestoreRemote implements RemoteDocs {
  final FirebaseFirestore db;
  final String uid;
  FirestoreRemote(this.db, this.uid);

  static const folders = [
    'settings',
    'timer',
    'milestones',
    'tasks',
    'sessions',
    'purchases',
    'days',
  ];

  CollectionReference<Map<String, dynamic>> _col(String folder) =>
      db.collection('users').doc(uid).collection(folder);

  @override
  Stream<Docs> watch() {
    late StreamController<Docs> out;
    final latest = <String, Docs>{};
    final subs = <StreamSubscription>[];
    void emit() {
      if (latest.length < folders.length) return; // wait for all of them
      out.add({for (final part in latest.values) ...part});
    }

    out = StreamController<Docs>(
      onListen: () {
        for (final f in folders) {
          subs.add(
            _col(f).snapshots().listen((snap) {
              latest[f] = {
                for (final d in snap.docs) '$f/${d.id}': _plain(d.data()),
              };
              emit();
            }, onError: out.addError),
          );
        }
      },
      onCancel: () async {
        for (final s in subs) {
          await s.cancel();
        }
      },
    );
    return out.stream;
  }

  @override
  Future<void> write(Map<String, Map<String, dynamic>?> changes) async {
    final entries = changes.entries.toList();
    // Firestore takes at most 500 writes per batch.
    for (var i = 0; i < entries.length; i += 400) {
      final batch = db.batch();
      for (final e in entries.skip(i).take(400)) {
        final slash = e.key.indexOf('/');
        final ref = _col(e.key.substring(0, slash))
            .doc(e.key.substring(slash + 1));
        if (e.value == null) {
          batch.delete(ref);
        } else {
          batch.set(ref, e.value!);
        }
      }
      await batch.commit();
    }
  }

  /// Nested maps from the plugin may not be typed as String-keyed maps.
  static Map<String, dynamic> _plain(Map<String, dynamic> m) => {
    for (final e in m.entries) e.key: _value(e.value),
  };

  static Object? _value(Object? v) => switch (v) {
    Map() => {for (final e in v.entries) e.key as String: _value(e.value)},
    List() => [for (final x in v) _value(x)],
    _ => v,
  };
}
