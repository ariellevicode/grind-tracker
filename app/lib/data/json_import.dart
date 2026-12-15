import 'dart:convert';

import 'package:grind_core/grind_core.dart';

import 'models.dart';

/// One planned change, for the preview.
class ImportChange {
  final String kind; // 'add' | 'update' | 'delete' | 'skip'
  final String id;
  final String title;

  /// For updates: the fields that change.
  final List<String> fields;

  /// Why something was skipped or kept, shown under the line.
  final String? note;

  const ImportChange(
    this.kind,
    this.id,
    this.title, {
    this.fields = const [],
    this.note,
  });
}

/// The result of reading an import: either errors (nothing is imported) or
/// the changes to show in the preview and apply on confirm.
class ImportPlan {
  final List<String> errors;
  final List<ImportChange> milestoneChanges;
  final List<ImportChange> taskChanges;
  final List<Map<String, dynamic>> _milestones;
  final List<Map<String, dynamic>> _tasks;

  ImportPlan._(
    this.errors,
    this.milestoneChanges,
    this.taskChanges,
    this._milestones,
    this._tasks,
  );

  bool get ok => errors.isEmpty;

  int count(String kind) =>
      milestoneChanges.where((c) => c.kind == kind).length +
      taskChanges.where((c) => c.kind == kind).length;

  bool get isEmpty => count('add') + count('update') + count('delete') == 0;
}

const _topKeys = {'schema', 'milestones', 'tasks', 'exportedAt', 'summary'};
const _milestoneKeys = {'id', 'title', 'order', 'delete'};
const _taskKeys = {
  'id', 'milestone', 'order', 'title', 'description', 'doneWhen',
  'estimateHours', 'plannedDate', 'status', 'notes', 'delete', 'forceStatus',
  // Written by the export; accepted and ignored so an export can be pasted
  // back unchanged.
  'doneAt', 'hoursSpent',
};
const _taskEditable = [
  'milestone',
  'order',
  'title',
  'description',
  'doneWhen',
  'estimateHours',
  'plannedDate',
  'status',
  'notes',
];

/// Reads [text] against the current [data] and plans the import. Never
/// changes [data].
ImportPlan planImport(String text, TrackerData data) {
  final errors = <String>[];
  final mChanges = <ImportChange>[];
  final tChanges = <ImportChange>[];
  final mOut = <Map<String, dynamic>>[];
  final tOut = <Map<String, dynamic>>[];
  ImportPlan fail() =>
      ImportPlan._(errors, const [], const [], const [], const []);

  Object? root;
  try {
    root = jsonDecode(text);
  } on FormatException catch (e) {
    errors.add(
      'This is not valid JSON: ${e.message}'
      '${e.offset != null ? ' (at character ${e.offset})' : ''}.',
    );
    return fail();
  }
  if (root is! Map<String, dynamic>) {
    errors.add(
      'The JSON must be an object with "schema", "milestones" and "tasks".',
    );
    return fail();
  }
  for (final k in root.keys) {
    if (!_topKeys.contains(k)) errors.add('Unknown top-level field "$k".');
  }
  if (root['schema'] != 1) {
    errors.add('"schema" must be 1 (found ${jsonEncode(root['schema'])}).');
  }

  List<Map<String, dynamic>> listOf(String key) {
    final v = root as Map<String, dynamic>;
    if (!v.containsKey(key) || v[key] == null) return const [];
    if (v[key] is! List) {
      errors.add('"$key" must be a list.');
      return const [];
    }
    final out = <Map<String, dynamic>>[];
    final list = v[key] as List;
    for (var i = 0; i < list.length; i++) {
      if (list[i] is Map<String, dynamic>) {
        out.add(list[i] as Map<String, dynamic>);
      } else {
        errors.add('$key[$i] must be an object.');
      }
    }
    return out;
  }

  final milestones = listOf('milestones');
  final tasks = listOf('tasks');

  String where(String key, int i, Map<String, dynamic> e) =>
      e['id'] is String ? '$key[$i] ("${e['id']}")' : '$key[$i]';

  // ------------------------------------------------------------- milestones
  final existingM = {for (final m in data.milestones) m.id: m};
  final seenM = <String>{};
  final finalMilestones = {...existingM.keys};
  for (var i = 0; i < milestones.length; i++) {
    final e = milestones[i];
    final at = where('milestones', i, e);
    final before = errors.length;
    for (final k in e.keys) {
      if (!_milestoneKeys.contains(k)) errors.add('$at: unknown field "$k".');
    }
    final id = e['id'];
    if (id is! String || id.trim().isEmpty) {
      errors.add('$at: "id" must be a non-empty text.');
      continue;
    }
    if (!seenM.add(id)) errors.add('$at: id "$id" appears twice.');
    final del = e['delete'];
    if (del != null && del != true) {
      errors.add('$at: "delete" can only be true.');
    }
    if (e.containsKey('title') && e['title'] is! String) {
      errors.add('$at: "title" must be text.');
    }
    if (e.containsKey('order') && !_isInt(e['order'])) {
      errors.add('$at: "order" must be a whole number.');
    }
    if (errors.length > before) continue;

    if (del == true) {
      if (e.keys.any((k) => k != 'id' && k != 'delete')) {
        errors.add('$at: a delete entry takes only "id" and "delete".');
      } else if (existingM.containsKey(id)) {
        mChanges.add(ImportChange('delete', id, existingM[id]!.title));
        finalMilestones.remove(id);
        mOut.add(e);
      } else {
        mChanges.add(
          ImportChange('skip', id, id, note: 'Not found, nothing to delete.'),
        );
      }
    } else if (existingM.containsKey(id)) {
      final m = existingM[id]!;
      final fields = [
        if (e.containsKey('title') && e['title'] != m.title) 'title',
        if (e.containsKey('order') && (e['order'] as num).toInt() != m.order)
          'order',
      ];
      if (fields.isNotEmpty) {
        mChanges.add(
          ImportChange(
            'update',
            id,
            (e['title'] as String?) ?? m.title,
            fields: fields,
          ),
        );
        mOut.add(e);
      }
    } else {
      if (e['title'] is! String || (e['title'] as String).trim().isEmpty) {
        errors.add('$at: a new milestone needs a "title".');
        continue;
      }
      mChanges.add(ImportChange('add', id, e['title'] as String));
      finalMilestones.add(id);
      mOut.add(e);
    }
  }

  // ------------------------------------------------------------------ tasks
  final existingT = {for (final t in data.tasks) t.id: t};
  final seenT = <String>{};
  final finalTaskMilestone = {for (final t in data.tasks) t.id: t.milestone};
  for (var i = 0; i < tasks.length; i++) {
    final e = tasks[i];
    final at = where('tasks', i, e);
    final before = errors.length;
    for (final k in e.keys) {
      if (!_taskKeys.contains(k)) errors.add('$at: unknown field "$k".');
    }
    final id = e['id'];
    if (id is! String || id.trim().isEmpty) {
      errors.add('$at: "id" must be a non-empty text.');
      continue;
    }
    if (!seenT.add(id)) errors.add('$at: id "$id" appears twice.');
    final del = e['delete'];
    if (del != null && del != true) {
      errors.add('$at: "delete" can only be true.');
    }
    for (final k in [
      'milestone',
      'title',
      'description',
      'doneWhen',
      'notes',
    ]) {
      if (e.containsKey(k) && e[k] is! String) {
        errors.add('$at: "$k" must be text.');
      }
    }
    if (e.containsKey('order') && !_isInt(e['order'])) {
      errors.add('$at: "order" must be a whole number.');
    }
    if (e.containsKey('estimateHours') &&
        e['estimateHours'] != null &&
        (e['estimateHours'] is! num || (e['estimateHours'] as num) < 0)) {
      errors.add('$at: "estimateHours" must be a number of hours (0 or more).');
    }
    if (e.containsKey('plannedDate') && e['plannedDate'] != null) {
      final p = e['plannedDate'];
      if (p is! String ||
          !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(p) ||
          Day.parse(p).toString() != p) {
        errors.add('$at: "plannedDate" must be a date like "2026-12-17".');
      }
    }
    if (e.containsKey('status') &&
        !TaskStatus.values.any((s) => s.name == e['status'])) {
      errors.add('$at: "status" must be "todo", "doing" or "done".');
    }
    if (e.containsKey('forceStatus') && e['forceStatus'] is! bool) {
      errors.add('$at: "forceStatus" must be true or false.');
    }
    if (errors.length > before) continue;

    if (del == true) {
      if (e.keys.any((k) => k != 'id' && k != 'delete')) {
        errors.add('$at: a delete entry takes only "id" and "delete".');
      } else if (existingT.containsKey(id)) {
        tChanges.add(ImportChange('delete', id, existingT[id]!.title));
        finalTaskMilestone.remove(id);
        tOut.add(e);
      } else {
        tChanges.add(
          ImportChange('skip', id, id, note: 'Not found, nothing to delete.'),
        );
      }
      continue;
    }

    final existing = existingT[id];
    if (existing == null) {
      if (e['title'] is! String || (e['title'] as String).trim().isEmpty) {
        errors.add('$at: a new task needs a "title".');
        continue;
      }
      if (e['milestone'] is! String) {
        errors.add('$at: a new task needs a "milestone".');
        continue;
      }
      finalTaskMilestone[id] = e['milestone'] as String;
      tChanges.add(ImportChange('add', id, e['title'] as String));
      tOut.add(e);
      continue;
    }

    // Update: only the fields present, and a done task keeps "done".
    final current = existing.toJson();
    final fields = <String>[];
    String? note;
    for (final k in _taskEditable) {
      if (!e.containsKey(k)) continue;
      if (k == 'status' &&
          existing.status == TaskStatus.done &&
          e['status'] != 'done' &&
          e['forceStatus'] != true) {
        note = 'Already done, status left as done (add "forceStatus": true to change it).';
        continue;
      }
      final same = k == 'estimateHours'
          ? (e[k] as num?)?.toDouble() == existing.estimateHours
          : jsonEncode(e[k]) == jsonEncode(current[k]);
      if (!same) fields.add(k);
    }
    if (fields.contains('milestone')) {
      finalTaskMilestone[id] = e['milestone'] as String;
    }
    if (fields.isNotEmpty) {
      tChanges.add(
        ImportChange(
          'update',
          id,
          (e['title'] as String?) ?? existing.title,
          fields: fields,
          note: note,
        ),
      );
      tOut.add(e);
    } else if (note != null) {
      tChanges.add(ImportChange('skip', id, existing.title, note: note));
    }
  }

  // ------------------------------------------------------- cross checks
  for (final c in tChanges.where(
    (c) => c.kind == 'add' || c.kind == 'update',
  )) {
    final m = finalTaskMilestone[c.id];
    if (m != null && !finalMilestones.contains(m)) {
      errors.add('Task "${c.id}": milestone "$m" does not exist.');
    }
  }
  for (final c in mChanges.where((c) => c.kind == 'delete')) {
    final left = finalTaskMilestone.entries
        .where((e) => e.value == c.id)
        .map((e) => e.key);
    if (left.isNotEmpty) {
      errors.add(
        'Milestone "${c.id}" still has tasks (${left.join(', ')}); '
        'delete or move them in the same import.',
      );
    }
  }

  if (errors.isNotEmpty) return fail();
  return ImportPlan._(errors, mChanges, tChanges, mOut, tOut);
}

bool _isInt(Object? v) => v is int || (v is double && v == v.roundToDouble());

/// Applies a plan made by [planImport] to [data].
void applyImport(ImportPlan plan, TrackerData data, DateTime now) {
  if (!plan.ok) throw StateError('Cannot apply an import with errors');

  for (final e in plan._milestones) {
    final id = e['id'] as String;
    final idx = data.milestones.indexWhere((m) => m.id == id);
    if (e['delete'] == true) {
      if (idx >= 0) data.milestones.removeAt(idx);
    } else if (idx >= 0) {
      final m = data.milestones[idx];
      if (e.containsKey('title')) m.title = e['title'] as String;
      if (e.containsKey('order')) m.order = (e['order'] as num).toInt();
    } else {
      final maxOrder = data.milestones.fold<int>(
        0,
        (a, m) => m.order > a ? m.order : a,
      );
      data.milestones.add(
        Milestone(
          id: id,
          title: e['title'] as String,
          order: e.containsKey('order')
              ? (e['order'] as num).toInt()
              : maxOrder + 1,
        ),
      );
    }
  }

  for (final e in plan._tasks) {
    final id = e['id'] as String;
    final idx = data.tasks.indexWhere((t) => t.id == id);
    if (e['delete'] == true) {
      if (idx >= 0) data.tasks.removeAt(idx);
      continue;
    }
    if (idx < 0) {
      final milestone = e['milestone'] as String;
      final maxOrder = data.tasks
          .where((t) => t.milestone == milestone)
          .fold<int>(0, (a, t) => t.order > a ? t.order : a);
      final status = e.containsKey('status')
          ? parseStatus(e['status'] as String)
          : TaskStatus.todo;
      data.tasks.add(
        TaskItem(
          id: id,
          milestone: milestone,
          order: e.containsKey('order')
              ? (e['order'] as num).toInt()
              : maxOrder + 1,
          title: e['title'] as String,
          description: (e['description'] as String?) ?? '',
          doneWhen: (e['doneWhen'] as String?) ?? '',
          estimateHours: (e['estimateHours'] as num?)?.toDouble(),
          plannedDate: e['plannedDate'] == null
              ? null
              : Day.parse(e['plannedDate'] as String),
          status: status,
          notes: (e['notes'] as String?) ?? '',
          doneAt: status == TaskStatus.done ? now : null,
          createdAt: now,
          updatedAt: now,
        ),
      );
      continue;
    }
    final t = data.tasks[idx];
    if (e.containsKey('milestone')) t.milestone = e['milestone'] as String;
    if (e.containsKey('order')) t.order = (e['order'] as num).toInt();
    if (e.containsKey('title')) t.title = e['title'] as String;
    if (e.containsKey('description')) {
      t.description = e['description'] as String;
    }
    if (e.containsKey('doneWhen')) t.doneWhen = e['doneWhen'] as String;
    if (e.containsKey('notes')) t.notes = e['notes'] as String;
    if (e.containsKey('estimateHours')) {
      t.estimateHours = (e['estimateHours'] as num?)?.toDouble();
    }
    if (e.containsKey('plannedDate')) {
      t.plannedDate = e['plannedDate'] == null
          ? null
          : Day.parse(e['plannedDate'] as String);
    }
    if (e.containsKey('status')) {
      final s = parseStatus(e['status'] as String);
      final protected =
          t.status == TaskStatus.done &&
          s != TaskStatus.done &&
          e['forceStatus'] != true;
      if (!protected && s != t.status) {
        t.status = s;
        t.doneAt = s == TaskStatus.done ? now : null;
      }
    }
    t.updatedAt = now;
  }
}
