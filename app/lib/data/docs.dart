import 'package:grind_core/grind_core.dart';

import 'models.dart';

/// One document per path, like `tasks/ins-03` (spec section 10). All paths
/// are relative to the signed-in user's own folder in Firestore.
typedef Docs = Map<String, Map<String, dynamic>>;

const settingsPath = 'settings/main';
const timerPath = 'timer/current';

/// Splits the data into documents. [ledger] adds the derived `days/...`
/// documents for days that have ended (a cache; nothing reads them back).
Docs toDocs(TrackerData data, {Ledger? ledger}) {
  final docs = <String, Map<String, dynamic>>{
    settingsPath: {
      'firstDay': data.firstDay.toString(),
      'settingsHistory': [
        for (final v in data.settings.versions) settingsVersionToJson(v),
      ],
      'appSettings': data.appSettings.toJson(),
      'coverChoices': {
        for (final e in data.coverChoices.entries)
          e.key.toString(): e.value.name,
      },
    },
    for (final m in data.milestones) 'milestones/${m.id}': m.toJson(),
    for (final t in data.tasks) 'tasks/${t.id}': t.toJson(),
    for (final s in data.sessions) 'sessions/${s.id}': sessionToJson(s),
    for (final p in data.purchases) 'purchases/${p.day}': purchaseToJson(p),
    if (data.timer != null) timerPath: data.timer!.toJson(),
  };
  if (ledger != null) {
    for (final r in ledger.days) {
      if (r.closed) docs['days/${r.day}'] = dayToJson(r);
    }
  }
  return docs;
}

Map<String, dynamic> dayToJson(DayRecord r) => {
  'day': r.day.toString(),
  'state': r.state.name,
  'minutes': r.workedMinutes,
  'goalMinutes': r.goalMinutes,
  'debtOwed': r.debtOwedMinutes,
  'debtCreated': r.debtCreatedMinutes,
  'netChange': r.netChangeMinutes,
  'balanceAfter': r.balanceAfterMinutes,
};

/// True when the documents hold any data at all.
bool hasData(Docs docs) => docs.containsKey(settingsPath);

/// Builds the data back from documents. The idle prompt is local to one
/// laptop and never synced, so it is passed in.
TrackerData fromDocs(Docs docs, {IdlePrompt? idlePrompt}) {
  final s = docs[settingsPath]!;
  Iterable<Map<String, dynamic>> under(String folder) => [
    for (final e in docs.entries)
      if (e.key.startsWith('$folder/')) e.value,
  ];
  return TrackerData(
    firstDay: Day.parse(s['firstDay'] as String),
    milestones: under('milestones').map(Milestone.fromJson).toList(),
    tasks: under('tasks').map(TaskItem.fromJson).toList(),
    sessions: under('sessions').map(sessionFromJson).toList(),
    timer: docs[timerPath] == null
        ? null
        : TimerState.fromJson(docs[timerPath]!),
    idlePrompt: idlePrompt,
    settings: SettingsHistory([
      for (final v in (s['settingsHistory'] as List))
        settingsVersionFromJson(Map<String, dynamic>.from(v as Map)),
    ]),
    appSettings: s['appSettings'] == null
        ? null
        : AppSettings.fromJson(
            Map<String, dynamic>.from(s['appSettings'] as Map),
          ),
    purchases: under('purchases').map(purchaseFromJson).toList(),
    coverChoices: {
      for (final e in ((s['coverChoices'] as Map?) ?? const {}).entries)
        Day.parse(e.key as String): CoverChoice.values.byName(
          e.value as String,
        ),
    },
  );
}

/// What has to be written to turn [before] into [after]: changed or new
/// documents, and null for deleted ones.
Map<String, Map<String, dynamic>?> diffDocs(Docs before, Docs after) => {
  for (final e in after.entries)
    if (!deepEquals(before[e.key], e.value)) e.key: e.value,
  for (final k in before.keys)
    if (!after.containsKey(k)) k: null,
};

/// Compares JSON-like values. Numbers compare by value (Firestore may give
/// back 2.0 for 2), and map key order doesn't matter.
bool deepEquals(Object? a, Object? b) {
  if (a is num && b is num) return a == b;
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final k in a.keys) {
      if (!b.containsKey(k) || !deepEquals(a[k], b[k])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!deepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}
