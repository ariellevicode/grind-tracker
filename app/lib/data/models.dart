import 'package:grind_core/grind_core.dart';

/// Task status.
enum TaskStatus { todo, doing, done }

TaskStatus parseStatus(String s) =>
    TaskStatus.values.firstWhere((v) => v.name == s);

class Milestone {
  String id;
  String title;
  int order;

  Milestone({required this.id, required this.title, required this.order});

  Map<String, dynamic> toJson() => {'id': id, 'title': title, 'order': order};

  factory Milestone.fromJson(Map<String, dynamic> j) => Milestone(
    id: j['id'] as String,
    title: j['title'] as String,
    order: (j['order'] as num).toInt(),
  );
}

class TaskItem {
  String id;
  String milestone;
  int order;
  String title;
  String description;

  /// The concrete check that proves the task is done.
  String doneWhen;
  double? estimateHours;
  Day? plannedDate;
  TaskStatus status;
  String notes;
  DateTime? doneAt;
  DateTime createdAt;
  DateTime updatedAt;

  TaskItem({
    required this.id,
    required this.milestone,
    required this.order,
    required this.title,
    this.description = '',
    this.doneWhen = '',
    this.estimateHours,
    this.plannedDate,
    this.status = TaskStatus.todo,
    this.notes = '',
    this.doneAt,
    required this.createdAt,
    required this.updatedAt,
  });

  TaskItem copy() => TaskItem.fromJson(toJson());

  Map<String, dynamic> toJson() => {
    'id': id,
    'milestone': milestone,
    'order': order,
    'title': title,
    'description': description,
    'doneWhen': doneWhen,
    'estimateHours': estimateHours,
    'plannedDate': plannedDate?.toString(),
    'status': status.name,
    'notes': notes,
    'doneAt': doneAt?.toUtc().toIso8601String(),
    'createdAt': createdAt.toUtc().toIso8601String(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
  };

  factory TaskItem.fromJson(Map<String, dynamic> j) => TaskItem(
    id: j['id'] as String,
    milestone: j['milestone'] as String,
    order: (j['order'] as num).toInt(),
    title: j['title'] as String,
    description: (j['description'] as String?) ?? '',
    doneWhen: (j['doneWhen'] as String?) ?? '',
    estimateHours: (j['estimateHours'] as num?)?.toDouble(),
    plannedDate: j['plannedDate'] == null
        ? null
        : Day.parse(j['plannedDate'] as String),
    status: parseStatus(j['status'] as String),
    notes: (j['notes'] as String?) ?? '',
    doneAt: _time(j['doneAt']),
    createdAt: _time(j['createdAt'])!,
    updatedAt: _time(j['updatedAt'])!,
  );
}

DateTime? _time(Object? v) =>
    v == null ? null : DateTime.parse(v as String).toLocal();

String _iso(DateTime t) => t.toUtc().toIso8601String();

Map<String, dynamic> sessionToJson(Session s) => {
  'id': s.id,
  'start': _iso(s.start),
  'end': s.end == null ? null : _iso(s.end!),
  'device': s.device,
  'taskId': s.taskId,
  'manual': s.manual,
  'idleKept': s.idleKept,
};

Session sessionFromJson(Map<String, dynamic> j) => Session(
  id: j['id'] as String,
  start: _time(j['start'])!,
  end: _time(j['end']),
  device: (j['device'] as String?) ?? 'unknown',
  taskId: j['taskId'] as String?,
  manual: (j['manual'] as bool?) ?? false,
  idleKept: (j['idleKept'] as bool?) ?? false,
);

Map<String, dynamic> purchaseToJson(Purchase p) => {
  'day': p.day.toString(),
  'boughtAt': _iso(p.boughtAt),
  'cost': p.costMinutes,
  'cancelledAt': p.cancelledAt == null ? null : _iso(p.cancelledAt!),
};

Purchase purchaseFromJson(Map<String, dynamic> j) => Purchase(
  day: Day.parse(j['day'] as String),
  boughtAt: _time(j['boughtAt'])!,
  costMinutes: (j['cost'] as num).toInt(),
  cancelledAt: _time(j['cancelledAt']),
);

Map<String, dynamic> settingsVersionToJson(SettingsVersion v) => {
  'from': v.effectiveFrom.toString(),
  'goalMinutes': v.settings.dailyGoalMinutes,
  'rolloverHour': v.settings.rolloverHour,
  'restDaysEnabled': v.settings.restDaysEnabled,
  'restWeekdays': (v.settings.restWeekdays.toList()..sort()),
  'autoCover': v.settings.autoCoverShortDays,
};

SettingsVersion settingsVersionFromJson(Map<String, dynamic> j) =>
    SettingsVersion(
      Day.parse(j['from'] as String),
      RuleSettings(
        dailyGoalMinutes: (j['goalMinutes'] as num).toInt(),
        rolloverHour: (j['rolloverHour'] as num).toInt(),
        restDaysEnabled: j['restDaysEnabled'] as bool,
        restWeekdays: {
          for (final w in j['restWeekdays'] as List) (w as num).toInt(),
        },
        autoCoverShortDays: j['autoCover'] as bool,
      ),
    );

/// The running (or paused) timer: `timer/current`.
class TimerState {
  /// When this run was first started (survives pauses).
  DateTime runStartedAt;

  /// Start of the segment that is running now; null while paused.
  DateTime? segmentStart;

  /// Seconds of earlier segments in this run (idle-kept time included).
  int accumulatedSeconds;
  String? taskId;
  String device;

  TimerState({
    required this.runStartedAt,
    this.segmentStart,
    this.accumulatedSeconds = 0,
    this.taskId,
    required this.device,
  });

  bool get running => segmentStart != null;

  Map<String, dynamic> toJson() => {
    'runStartedAt': _iso(runStartedAt),
    'segmentStart': segmentStart == null ? null : _iso(segmentStart!),
    'accumulatedSeconds': accumulatedSeconds,
    'taskId': taskId,
    'device': device,
  };

  factory TimerState.fromJson(Map<String, dynamic> j) => TimerState(
    runStartedAt: _time(j['runStartedAt'])!,
    segmentStart: _time(j['segmentStart']),
    accumulatedSeconds: (j['accumulatedSeconds'] as num).toInt(),
    taskId: j['taskId'] as String?,
    device: j['device'] as String,
  );
}

/// An auto-pause waiting for "Were you working?".
class IdlePrompt {
  /// Last keyboard or mouse input before the pause.
  DateTime idleStart;

  /// When input came back; the prompt is shown from then on.
  DateTime? returnedAt;
  String? taskId;

  IdlePrompt({required this.idleStart, this.returnedAt, this.taskId});

  Map<String, dynamic> toJson() => {
    'idleStart': _iso(idleStart),
    'returnedAt': returnedAt == null ? null : _iso(returnedAt!),
    'taskId': taskId,
  };

  factory IdlePrompt.fromJson(Map<String, dynamic> j) => IdlePrompt(
    idleStart: _time(j['idleStart'])!,
    returnedAt: _time(j['returnedAt']),
    taskId: j['taskId'] as String?,
  );
}

/// Settings that don't change any numbers.
class AppSettings {
  int idleTimeoutMinutes;

  /// Notifications (spec section 5). Times are minutes after midnight, local.
  bool notificationsOn;
  int startNudgeAt;
  List<int> progressChecksAt;
  int dangerAt;
  int debtMorningAt;
  int quietStart;
  int quietEnd;

  AppSettings({
    this.idleTimeoutMinutes = 10,
    this.notificationsOn = true,
    this.startNudgeAt = 10 * 60,
    List<int>? progressChecksAt,
    this.dangerAt = 22 * 60,
    this.debtMorningAt = 8 * 60,
    this.quietStart = 0,
    this.quietEnd = 8 * 60,
  }) : progressChecksAt = progressChecksAt ?? [16 * 60, 20 * 60];

  Map<String, dynamic> toJson() => {
    'idleTimeoutMinutes': idleTimeoutMinutes,
    'notificationsOn': notificationsOn,
    'startNudgeAt': startNudgeAt,
    'progressChecksAt': progressChecksAt,
    'dangerAt': dangerAt,
    'debtMorningAt': debtMorningAt,
    'quietStart': quietStart,
    'quietEnd': quietEnd,
  };

  factory AppSettings.fromJson(Map<String, dynamic> j) {
    int? i(String k) => (j[k] as num?)?.toInt();
    return AppSettings(
      idleTimeoutMinutes: i('idleTimeoutMinutes') ?? 10,
      notificationsOn: j['notificationsOn'] as bool? ?? true,
      startNudgeAt: i('startNudgeAt') ?? 10 * 60,
      progressChecksAt: (j['progressChecksAt'] as List?)
          ?.map((e) => (e as num).toInt())
          .toList(),
      dangerAt: i('dangerAt') ?? 22 * 60,
      debtMorningAt: i('debtMorningAt') ?? 8 * 60,
      quietStart: i('quietStart') ?? 0,
      quietEnd: i('quietEnd') ?? 8 * 60,
    );
  }
}

/// Everything the app stores. Mirrors the Firestore collections in spec
/// section 10 so phase 3 can move it to Firestore one collection at a time.
class TrackerData {
  Day firstDay;
  List<Milestone> milestones;
  List<TaskItem> tasks;
  List<Session> sessions;
  TimerState? timer;
  IdlePrompt? idlePrompt;
  SettingsHistory settings;
  AppSettings appSettings;
  List<Purchase> purchases;
  Map<Day, CoverChoice> coverChoices;

  TrackerData({
    required this.firstDay,
    List<Milestone>? milestones,
    List<TaskItem>? tasks,
    List<Session>? sessions,
    this.timer,
    this.idlePrompt,
    SettingsHistory? settings,
    AppSettings? appSettings,
    List<Purchase>? purchases,
    Map<Day, CoverChoice>? coverChoices,
  }) : milestones = milestones ?? [],
       tasks = tasks ?? [],
       sessions = sessions ?? [],
       settings =
           settings ??
           SettingsHistory([SettingsVersion(firstDay, const RuleSettings())]),
       appSettings = appSettings ?? AppSettings(),
       purchases = purchases ?? [],
       coverChoices = coverChoices ?? {};

  Map<String, dynamic> toJson() => {
    'version': 1,
    'firstDay': firstDay.toString(),
    'milestones': [for (final m in milestones) m.toJson()],
    'tasks': [for (final t in tasks) t.toJson()],
    'sessions': [for (final s in sessions) sessionToJson(s)],
    'timer': timer?.toJson(),
    'idlePrompt': idlePrompt?.toJson(),
    'settingsHistory': [
      for (final v in settings.versions) settingsVersionToJson(v),
    ],
    'appSettings': appSettings.toJson(),
    'purchases': [for (final p in purchases) purchaseToJson(p)],
    'coverChoices': {
      for (final e in coverChoices.entries) e.key.toString(): e.value.name,
    },
  };

  factory TrackerData.fromJson(Map<String, dynamic> j) {
    List<Map<String, dynamic>> list(String k) => [
      for (final e in (j[k] as List? ?? const [])) e as Map<String, dynamic>,
    ];
    return TrackerData(
      firstDay: Day.parse(j['firstDay'] as String),
      milestones: list('milestones').map(Milestone.fromJson).toList(),
      tasks: list('tasks').map(TaskItem.fromJson).toList(),
      sessions: list('sessions').map(sessionFromJson).toList(),
      timer: j['timer'] == null
          ? null
          : TimerState.fromJson(j['timer'] as Map<String, dynamic>),
      idlePrompt: j['idlePrompt'] == null
          ? null
          : IdlePrompt.fromJson(j['idlePrompt'] as Map<String, dynamic>),
      settings: SettingsHistory(
        list('settingsHistory').map(settingsVersionFromJson).toList(),
      ),
      appSettings: j['appSettings'] == null
          ? null
          : AppSettings.fromJson(j['appSettings'] as Map<String, dynamic>),
      purchases: list('purchases').map(purchaseFromJson).toList(),
      coverChoices: {
        for (final e in ((j['coverChoices'] as Map?) ?? const {}).entries)
          Day.parse(e.key as String): CoverChoice.values.byName(
            e.value as String,
          ),
      },
    );
  }
}
