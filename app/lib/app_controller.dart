import 'dart:async';
import 'dart:convert';

import 'package:grind_core/grind_core.dart';
import 'package:material_ui/material_ui.dart';

import 'data/json_import.dart';
import 'data/models.dart';
import 'data/store.dart';
import 'platform/idle.dart';

/// Who is signed in, and how to sign out.
class Account {
  final String email;
  final Future<void> Function() signOut;
  const Account({required this.email, required this.signOut});
}

/// Holds the data, runs the timer and the idle check, and rebuilds the
/// ledger from the raw data whenever something changes.
class AppController extends ChangeNotifier {
  final Store store;
  final IdleSource idle;
  final DateTime Function() clock;
  final String device;

  /// The signed-in account, when the data syncs; null on a local-only setup.
  final Account? account;

  late TrackerData data;
  late Ledger ledger;
  Timer? _ticker;
  StreamSubscription<TrackerData>? _remoteSub;
  int _ids = 0;

  AppController({
    required this.store,
    this.idle = const NoIdleSource(),
    DateTime Function()? clock,
    this.device = 'laptop',
    this.account,
  }) : clock = clock ?? DateTime.now;

  /// Loads the data, or starts fresh with today as the first day of use.
  Future<void> init() async {
    final loaded = await store.load();
    if (loaded != null) {
      data = loaded;
    } else {
      final today = DayClock(SettingsHistory.single()).dayOf(clock());
      data = TrackerData(firstDay: today);
      await store.save(data);
    }
    _remoteSub = store.remoteChanges.listen(_onRemote);
    _rebuild();
  }

  /// Another device changed something. The idle prompt belongs to this
  /// device only, so it is kept.
  void _onRemote(TrackerData fresh) {
    fresh.idlePrompt = data.idlePrompt;
    data = fresh;
    _rebuild();
  }

  /// Last sync problem, if any.
  String? get syncError => store.syncError;

  /// Ticks once a second for the timer display and the idle check.
  void startTicking() {
    _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) => tick());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _remoteSub?.cancel();
    store.close();
    super.dispose();
  }

  void tick() {
    checkIdle();
    _rebuild();
  }

  void _rebuild() {
    ledger = Ledger(
      firstDay: data.firstDay,
      now: clock(),
      settings: data.settings,
      sessions: [
        ...data.sessions,
        if (data.timer?.running ?? false)
          Session(
            id: 'live',
            start: data.timer!.segmentStart!,
            taskId: data.timer!.taskId,
            device: data.timer!.device,
          ),
      ],
      purchases: data.purchases,
      coverChoices: data.coverChoices,
    );
    notifyListeners();
  }

  Future<void> _commit() async {
    _rebuild();
    await store.save(data, ledger: ledger);
  }

  String _newId(String prefix) =>
      '$prefix-$device-${clock().microsecondsSinceEpoch.toRadixString(36)}-${_ids++}';

  // -------------------------------------------------------------------- timer

  TimerState? get timer => data.timer;
  String? _selectedTaskId;

  /// The task the timer is on, or will start on.
  String? get selectedTaskId => data.timer?.taskId ?? _selectedTaskId;
  bool get running => data.timer?.running ?? false;

  /// The timer runs (or is paused) on another device.
  bool get timerElsewhere => data.timer != null && data.timer!.device != device;

  /// Time in the current run (all its segments).
  Duration get runElapsed {
    final t = data.timer;
    if (t == null) return Duration.zero;
    var s = t.accumulatedSeconds;
    if (t.segmentStart != null) {
      s += clock().difference(t.segmentStart!).inSeconds;
    }
    return Duration(seconds: s);
  }

  /// Starts or resumes the timer here. When it is running on another device,
  /// nothing happens and that device's name is returned, so the app can ask
  /// whether to move it ([moveTimerHere]).
  Future<String?> start({String? taskId}) async {
    if (data.idlePrompt != null) return null; // answer the prompt first
    final now = clock();
    final t = data.timer;
    if (t != null && t.running && t.device != device) return t.device;
    if (t != null) t.device = device; // a paused timer is taken over
    if (t == null) {
      data.timer = TimerState(
        runStartedAt: now,
        segmentStart: now,
        taskId: taskId ?? _selectedTaskId,
        device: device,
      );
    } else if (!t.running) {
      t.segmentStart = now;
      if (taskId != null) t.taskId = taskId;
    } else {
      return null;
    }
    await _commit();
    return null;
  }

  /// Ends the other device's running segment now and carries on here.
  Future<void> moveTimerHere() async {
    final t = data.timer;
    if (t == null) return;
    final now = clock();
    if (t.running) _closeSegment(now);
    t.device = device;
    t.segmentStart = now;
    await _commit();
  }

  void _closeSegment(DateTime end, {bool idleKept = false}) {
    final t = data.timer!;
    final start = t.segmentStart!;
    if (end.isAfter(start) && end.difference(start).inSeconds >= 1) {
      data.sessions.add(
        Session(
          id: _newId('s'),
          start: start,
          end: end,
          device: t.device,
          taskId: t.taskId,
          idleKept: idleKept,
        ),
      );
      t.accumulatedSeconds += end.difference(start).inSeconds;
    }
    t.segmentStart = null;
  }

  Future<void> pause() async {
    if (!running) return;
    _closeSegment(clock());
    await _commit();
  }

  Future<void> stop() async {
    if (data.timer == null) return;
    if (running) _closeSegment(clock());
    _selectedTaskId = data.timer!.taskId;
    data.timer = null;
    data.idlePrompt = null;
    await _commit();
  }

  /// Picks the task for the running timer. Time before the change stays with
  /// the old task.
  Future<void> setTimerTask(String? taskId) async {
    final t = data.timer;
    if (t == null) {
      _selectedTaskId = taskId;
      notifyListeners();
      return;
    }
    if (t.running) {
      final now = clock();
      _closeSegment(now);
      t.segmentStart = now;
    }
    t.taskId = taskId;
    await _commit();
  }

  // --------------------------------------------------------------------- idle

  IdlePrompt? get idlePrompt => data.idlePrompt;

  /// The prompt is shown once input has come back.
  bool get showIdlePrompt => data.idlePrompt?.returnedAt != null;

  /// Auto-pauses after the idle timeout and notes when input comes back.
  void checkIdle() {
    final idleFor = idle.idleTime();
    if (idleFor == null) return;
    final now = clock();
    final limit = Duration(minutes: data.appSettings.idleTimeoutMinutes);
    final prompt = data.idlePrompt;
    if (prompt == null &&
        running &&
        data.timer!.device == device &&
        idleFor >= limit) {
      // Pause at the last input; the idle minutes are not counted.
      final t = data.timer!;
      var idleStart = now.subtract(idleFor);
      if (idleStart.isBefore(t.segmentStart!)) idleStart = t.segmentStart!;
      _closeSegment(idleStart);
      data.idlePrompt = IdlePrompt(idleStart: idleStart, taskId: t.taskId);
      _commit();
    } else if (prompt != null && prompt.returnedAt == null && idleFor < limit) {
      final back = now.subtract(idleFor);
      prompt.returnedAt = back.isBefore(prompt.idleStart)
          ? prompt.idleStart
          : back;
      _commit();
    }
  }

  /// "Were you working?" Keep: the idle time is added (marked) and the timer
  /// carries on from when you came back. Discard: the timer stays paused.
  Future<void> answerIdle({required bool keep}) async {
    final p = data.idlePrompt;
    if (p == null) return;
    final back = p.returnedAt ?? clock();
    final t = data.timer;
    if (keep && back.difference(p.idleStart).inSeconds >= 1) {
      data.sessions.add(
        Session(
          id: _newId('s'),
          start: p.idleStart,
          end: back,
          device: device,
          taskId: p.taskId,
          idleKept: true,
        ),
      );
      // Carry on from when you came back, unless the timer was stopped or
      // moved to another device in the meantime.
      if (t != null && t.device == device && !t.running) {
        t.accumulatedSeconds += back.difference(p.idleStart).inSeconds;
        t.segmentStart = back;
      }
    }
    data.idlePrompt = null;
    await _commit();
  }

  // ---------------------------------------------------------- manual entries

  /// Adds time for a forgotten timer. Marked manual; never counted for the
  /// streak or the balance.
  Future<String?> addManual(
    DateTime start,
    DateTime end, {
    String? taskId,
  }) async {
    if (!end.isAfter(start)) return 'The end must be after the start.';
    if (end.isAfter(clock())) return 'The end cannot be in the future.';
    data.sessions.add(
      Session(
        id: _newId('m'),
        start: start,
        end: end,
        device: device,
        taskId: taskId,
        manual: true,
      ),
    );
    await _commit();
    return null;
  }

  /// Only manual entries can be deleted; timer sessions can't be edited.
  Future<void> deleteManual(String sessionId) async {
    data.sessions.removeWhere((s) => s.id == sessionId && s.manual);
    await _commit();
  }

  /// Sessions that touch [day], oldest first.
  List<Session> sessionsOn(Day day) {
    final from = ledger.clock.startOf(day), to = ledger.clock.endOf(day);
    final list =
        [
              ...data.sessions,
              if (running)
                Session(
                  id: 'live',
                  start: data.timer!.segmentStart!,
                  taskId: data.timer!.taskId,
                  device: data.timer!.device,
                ),
            ]
            .where(
              (s) => s.start.isBefore(to) && (s.end ?? clock()).isAfter(from),
            )
            .toList()
          ..sort((a, b) => a.start.compareTo(b.start));
    return list;
  }

  // ------------------------------------------------------- balance and days off

  Future<String?> buyDayOff(Day day) async {
    final check = ledger.checkBuy(day);
    if (!check.allowed) return buyRefusalText(check.refusal!);
    data.purchases.add(ledger.buy(day));
    await _commit();
    return null;
  }

  /// Bought days that haven't ended yet.
  List<Purchase> get upcomingPurchases => [
    for (final p in data.purchases)
      if (p.cancelledAt == null && p.day >= ledger.today) p,
  ]..sort((a, b) => a.day.compareTo(b.day));

  Future<void> cancelPurchase(Purchase p) async {
    if (!ledger.canCancel(p)) return;
    final i = data.purchases.indexOf(p);
    data.purchases[i] = p.cancel(clock());
    await _commit();
  }

  Future<void> chooseCover(Day day, CoverChoice choice) async {
    data.coverChoices[day] = choice;
    await _commit();
  }

  // ----------------------------------------------------------------- settings

  RuleSettings get todaySettings => data.settings.settingsFor(ledger.today);

  /// Settings that start tomorrow, if a change is waiting.
  RuleSettings? get pendingSettings {
    final tomorrow = data.settings.settingsFor(ledger.today.next);
    return identical(tomorrow, todaySettings) ? null : tomorrow;
  }

  /// Rule settings change from tomorrow, never for today or past days.
  Future<void> changeRules(RuleSettings to) async {
    data.settings = data.settings.change(today: ledger.today, to: to);
    await _commit();
  }

  /// Changes the notification and other app settings (synced).
  Future<void> updateAppSettings(void Function(AppSettings s) change) async {
    change(data.appSettings);
    await _commit();
  }

  Future<void> setIdleTimeout(int minutes) async {
    data.appSettings.idleTimeoutMinutes = minutes;
    await _commit();
  }

  // -------------------------------------------------------------------- tasks

  List<Milestone> get milestones => [...data.milestones]
    ..sort(
      (a, b) => a.order != b.order
          ? a.order.compareTo(b.order)
          : a.id.compareTo(b.id),
    );

  List<TaskItem> tasksIn(String milestoneId) =>
      data.tasks.where((t) => t.milestone == milestoneId).toList()..sort(
        (a, b) => a.order != b.order
            ? a.order.compareTo(b.order)
            : a.id.compareTo(b.id),
      );

  /// All tasks in display order.
  List<TaskItem> get orderedTasks => [
    for (final m in milestones) ...tasksIn(m.id),
    ...data.tasks.where(
      (t) => !data.milestones.any((m) => m.id == t.milestone),
    ),
  ];

  TaskItem? get nextUp {
    for (final t in orderedTasks) {
      if (t.status == TaskStatus.todo) return t;
    }
    return null;
  }

  TaskItem? taskById(String? id) {
    if (id == null) return null;
    for (final t in data.tasks) {
      if (t.id == id) return t;
    }
    return null;
  }

  /// Minutes spent on a task: timer and manual entries.
  int minutesOnTask(String taskId) {
    var seconds = 0;
    for (final s in data.sessions) {
      if (s.taskId == taskId && s.end != null) {
        seconds += s.end!.difference(s.start).inSeconds;
      }
    }
    if (running && data.timer!.taskId == taskId) {
      seconds += clock().difference(data.timer!.segmentStart!).inSeconds;
    }
    return seconds ~/ 60;
  }

  Future<Milestone> addMilestone(String title) async {
    final order =
        data.milestones.fold<int>(0, (a, m) => m.order > a ? m.order : a) + 1;
    final m = Milestone(id: _newId('ms'), title: title, order: order);
    data.milestones.add(m);
    await _commit();
    return m;
  }

  Future<void> renameMilestone(String id, String title) async {
    data.milestones.firstWhere((m) => m.id == id).title = title;
    await _commit();
  }

  /// Only an empty milestone can be deleted.
  Future<bool> deleteMilestone(String id) async {
    if (data.tasks.any((t) => t.milestone == id)) return false;
    data.milestones.removeWhere((m) => m.id == id);
    await _commit();
    return true;
  }

  Future<void> moveMilestone(String id, int delta) async {
    final list = milestones;
    final i = list.indexWhere((m) => m.id == id);
    final j = i + delta;
    if (i < 0 || j < 0 || j >= list.length) return;
    list.insert(j, list.removeAt(i));
    for (var k = 0; k < list.length; k++) {
      list[k].order = k + 1;
    }
    await _commit();
  }

  /// Saves a new or edited task. A new task goes to the end of its milestone.
  Future<void> saveTask(TaskItem task) async {
    final now = clock();
    final i = data.tasks.indexWhere((t) => t.id == task.id);
    if (i < 0) {
      task.order =
          tasksIn(task.milestone)
              .fold<int>(0, (a, t) => t.order > a ? t.order : a) +
          1;
      task.createdAt = now;
      data.tasks.add(task);
    } else {
      final old = data.tasks[i];
      if (old.milestone != task.milestone) {
        task.order =
            tasksIn(task.milestone)
                .fold<int>(0, (a, t) => t.order > a ? t.order : a) +
            1;
      }
      data.tasks[i] = task;
    }
    task.updatedAt = now;
    await _commit();
  }

  TaskItem newTask(String milestoneId) {
    final now = clock();
    return TaskItem(
      id: _newId('t'),
      milestone: milestoneId,
      order: 0,
      title: '',
      createdAt: now,
      updatedAt: now,
    );
  }

  Future<void> deleteTask(String id) async {
    data.tasks.removeWhere((t) => t.id == id);
    await _commit();
  }

  /// Marking done records the date. (The screen asks for confirmation.)
  Future<void> setStatus(String id, TaskStatus status) async {
    final t = data.tasks.firstWhere((t) => t.id == id);
    if (t.status == status) return;
    t.status = status;
    t.doneAt = status == TaskStatus.done ? clock() : null;
    t.updatedAt = clock();
    await _commit();
  }

  /// Moves a task within its milestone (drag to reorder). [newIndex] is the
  /// final position after removal.
  Future<void> reorderTask(
    String milestoneId,
    int oldIndex,
    int newIndex,
  ) async {
    final list = tasksIn(milestoneId);
    list.insert(newIndex, list.removeAt(oldIndex));
    for (var k = 0; k < list.length; k++) {
      list[k].order = k + 1;
    }
    await _commit();
  }

  // ----------------------------------------------------------- import / export

  ImportPlan planJsonImport(String text) => planImport(text, data);

  Future<void> applyJsonImport(ImportPlan plan) async {
    applyImport(plan, data, clock());
    await _commit();
  }

  /// All tasks plus a summary of the last 14 days, for the assistant.
  String exportJson() {
    final l = ledger;
    final last = l.days.length > 14
        ? l.days.sublist(l.days.length - 14)
        : l.days;
    final out = {
      'schema': 1,
      'exportedAt': clock().toUtc().toIso8601String(),
      'milestones': [for (final m in milestones) m.toJson()],
      'tasks': [
        for (final t in orderedTasks)
          {
            'id': t.id,
            'milestone': t.milestone,
            'order': t.order,
            'title': t.title,
            'description': t.description,
            'doneWhen': t.doneWhen,
            'estimateHours': t.estimateHours,
            'plannedDate': t.plannedDate?.toString(),
            'status': t.status.name,
            'notes': t.notes,
            'doneAt': t.doneAt == null
                ? null
                : Day(
                    t.doneAt!.year,
                    t.doneAt!.month,
                    t.doneAt!.day,
                  ).toString(),
            'hoursSpent': double.parse(
              (minutesOnTask(t.id) / 60).toStringAsFixed(2),
            ),
          },
      ],
      'summary': {
        'days': [
          for (final d in last)
            {
              'date': d.day.toString(),
              'minutes': d.workedMinutes,
              'manualMinutes': d.manualMinutes,
              'goalMinutes': d.goalMinutes,
              'debtOwedMinutes': d.debtOwedMinutes,
              'state': _stateWord(d.state),
            },
        ],
        'currentStreak': l.currentStreak,
        'bestStreak': l.bestStreak,
        'debt': l.debt == null
            ? null
            : {
                'owedMinutes': l.debt!.owedMinutes,
                'dueDay': l.debt!.dueDay.toString(),
              },
        'netBalanceMinutes': l.balanceMinutes,
        'boughtDays': [
          for (final d in last)
            if (d.state == DayState.bought) d.day.toString(),
        ],
        'coveredDays': [
          for (final d in last)
            if (d.state == DayState.covered) d.day.toString(),
        ],
      },
    };
    return const JsonEncoder.withIndent('  ').convert(out);
  }
}

String _stateWord(DayState s) => switch (s) {
  DayState.debtPending => 'missed (debt pending)',
  DayState.awaitingChoice => 'short (waiting for cover or debt)',
  DayState.inProgress => 'today',
  _ => s.name,
};

String buyRefusalText(BuyRefusal r) => switch (r) {
  BuyRefusal.beforeFirstDay => 'That day is before you started.',
  BuyRefusal.dayEnded => 'That day is already over.',
  BuyRefusal.restDay => 'That day is a rest day.',
  BuyRefusal.alreadyBought => 'That day is already bought.',
  BuyRefusal.notEnoughBalance => 'The balance must be at least the daily goal.',
};
