import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:grind_core/grind_core.dart';
import 'package:grind_tracker/data/json_import.dart';
import 'package:grind_tracker/data/models.dart';

final now = DateTime(2026, 12, 15, 12);

TrackerData base() {
  final d = TrackerData(firstDay: Day(2026, 12, 1));
  d.milestones.add(Milestone(id: 'ins', title: 'INS', order: 1));
  d.tasks.addAll([
    TaskItem(
      id: 'ins-01',
      milestone: 'ins',
      order: 1,
      title: 'Read the IMU',
      createdAt: now,
      updatedAt: now,
    ),
    TaskItem(
      id: 'ins-02',
      milestone: 'ins',
      order: 2,
      title: 'Calibrate',
      status: TaskStatus.done,
      doneAt: DateTime(2026, 12, 10),
      createdAt: now,
      updatedAt: now,
    ),
    TaskItem(
      id: 'old-07',
      milestone: 'ins',
      order: 7,
      title: 'Old idea',
      createdAt: now,
      updatedAt: now,
    ),
  ]);
  return d;
}

String j(Object o) => jsonEncode(o);

void main() {
  test('the spec example: add, update only present fields, delete, leave the rest', () {
    final d = base();
    final plan = planImport(
      j({
        'schema': 1,
        'milestones': [
          {'id': 'ins', 'title': 'INS', 'order': 1},
          {'id': 'ctl', 'title': 'Control', 'order': 2},
        ],
        'tasks': [
          {
            'id': 'ins-03',
            'milestone': 'ins',
            'order': 3,
            'title': 'Propagate: position integration',
            'description': '...',
            'doneWhen':
                'At rest with zero bias, position stays within 1 mm after 60 s',
            'estimateHours': 2,
            'plannedDate': '2026-12-17',
            'status': 'todo',
          },
          {'id': 'ins-01', 'estimateHours': 1.5},
          {'id': 'old-07', 'delete': true},
        ],
      }),
      d,
    );
    expect(plan.errors, isEmpty);
    expect(plan.count('add'), 2); // milestone ctl + task ins-03
    expect(plan.count('update'), 1);
    expect(plan.count('delete'), 1);
    final upd = plan.taskChanges.firstWhere((c) => c.id == 'ins-01');
    expect(upd.fields, ['estimateHours']);

    applyImport(plan, d, now);
    expect(d.milestones.map((m) => m.id), containsAll(['ins', 'ctl']));
    expect(
      d.tasks.map((t) => t.id),
      unorderedEquals(['ins-01', 'ins-02', 'ins-03']),
    );
    final t1 = d.tasks.firstWhere((t) => t.id == 'ins-01');
    expect(
      t1.title,
      'Read the IMU',
      reason: 'fields not present are left alone',
    );
    expect(t1.estimateHours, 1.5);
    final t3 = d.tasks.firstWhere((t) => t.id == 'ins-03');
    expect(t3.plannedDate, Day(2026, 12, 17));
    expect(t3.doneWhen, startsWith('At rest'));
  });

  test('a done task keeps its status unless forceStatus is set', () {
    final d = base();
    var plan = planImport(
      j({
        'schema': 1,
        'tasks': [
          {'id': 'ins-02', 'status': 'todo'},
        ],
      }),
      d,
    );
    expect(plan.ok, isTrue);
    expect(plan.isEmpty, isTrue);
    expect(plan.taskChanges.single.note, contains('Already done'));
    applyImport(plan, d, now);
    expect(d.tasks.firstWhere((t) => t.id == 'ins-02').status, TaskStatus.done);

    plan = planImport(
      j({
        'schema': 1,
        'tasks': [
          {'id': 'ins-02', 'status': 'todo', 'forceStatus': true},
        ],
      }),
      d,
    );
    applyImport(plan, d, now);
    final t = d.tasks.firstWhere((t) => t.id == 'ins-02');
    expect(t.status, TaskStatus.todo);
    expect(t.doneAt, isNull);
  });

  test('marking done by import records the date', () {
    final d = base();
    applyImport(
      planImport(
        j({
          'schema': 1,
          'tasks': [
            {'id': 'ins-01', 'status': 'done'},
          ],
        }),
        d,
      ),
      d,
      now,
    );
    expect(d.tasks.first.doneAt, now);
  });

  group('errors: nothing is imported', () {
    void expectError(Object json, String part) {
      final d = base();
      final before = jsonEncode(d.toJson());
      final plan = planImport(json is String ? json : j(json), d);
      expect(plan.ok, isFalse);
      expect(plan.errors.join("\n"), contains(part));
      expect(() => applyImport(plan, d, now), throwsStateError);
      expect(jsonEncode(d.toJson()), before);
    }

    test(
      'invalid JSON',
      () => expectError('{"schema": 1, "tasks": [', 'not valid JSON'),
    );
    test(
      'unknown task field',
      () => expectError({
        'schema': 1,
        'tasks': [
          {'id': 'x', 'titel': 'typo'},
        ],
      }, 'unknown field "titel"'),
    );
    test(
      'unknown top-level field',
      () => expectError({
        'schema': 1,
        'todo': [],
      }, 'Unknown top-level field "todo"'),
    );
    test(
      'wrong schema',
      () => expectError({'schema': 2}, '"schema" must be 1'),
    );
    test(
      'bad status',
      () => expectError({
        'schema': 1,
        'tasks': [
          {'id': 'ins-01', 'status': 'finished'},
        ],
      }, '"status"'),
    );
    test(
      'bad date',
      () => expectError({
        'schema': 1,
        'tasks': [
          {'id': 'ins-01', 'plannedDate': '2026-02-30'},
        ],
      }, 'plannedDate'),
    );
    test(
      'new task without a title',
      () => expectError({
        'schema': 1,
        'tasks': [
          {'id': 'new', 'milestone': 'ins'},
        ],
      }, 'needs a "title"'),
    );
    test(
      'unknown milestone',
      () => expectError({
        'schema': 1,
        'tasks': [
          {'id': 'new', 'milestone': 'nope', 'title': 'X'},
        ],
      }, 'milestone "nope"'),
    );
    test(
      'deleting a milestone that still has tasks',
      () => expectError({
        'schema': 1,
        'milestones': [
          {'id': 'ins', 'delete': true},
        ],
      }, 'still has tasks'),
    );
    test(
      'the same id twice',
      () => expectError({
        'schema': 1,
        'tasks': [
          {'id': 'ins-01', 'title': 'a'},
          {'id': 'ins-01', 'title': 'b'},
        ],
      }, 'appears twice'),
    );
    test(
      'one bad entry blocks the good ones too',
      () => expectError({
        'schema': 1,
        'tasks': [
          {'id': 'ok', 'milestone': 'ins', 'title': 'Fine'},
          {
            'id': 'bad',
            'milestone': 'ins',
            'title': 'X',
            'estimateHours': 'two',
          },
        ],
      }, 'estimateHours'),
    );
  });

  test('deleting an id that does not exist is shown and skipped', () {
    final plan = planImport(
      j({
        'schema': 1,
        'tasks': [
          {'id': 'ghost', 'delete': true},
        ],
      }),
      base(),
    );
    expect(plan.ok, isTrue);
    expect(plan.taskChanges.single.kind, 'skip');
  });

  test('Hebrew text imports unchanged', () {
    final d = base();
    applyImport(
      planImport(
        j({
          'schema': 1,
          'tasks': [
            {'id': 'he-1', 'milestone': 'ins', 'title': 'לכייל את החיישן'},
          ],
        }),
        d,
      ),
      d,
      now,
    );
    expect(d.tasks.last.title, 'לכייל את החיישן');
  });
}
