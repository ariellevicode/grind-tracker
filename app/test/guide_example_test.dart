import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grind_core/grind_core.dart';
import 'package:grind_tracker/data/json_import.dart';
import 'package:grind_tracker/data/models.dart';

/// Keeps TASKS_JSON_GUIDE.md honest: its examples must import as it says.
void main() {
  final now = DateTime(2026, 12, 15, 12);
  TrackerData existing() {
    final d = TrackerData(firstDay: Day(2026, 12, 1));
    d.milestones.add(Milestone(id: 'm-docs', title: 'Docs', order: 1));
    for (final id in ['write-readme', 'old-task', 'old-spike']) {
      d.tasks.add(
        TaskItem(
          id: id,
          milestone: 'm-docs',
          order: d.tasks.length + 1,
          title: id,
          createdAt: now,
          updatedAt: now,
        ),
      );
    }
    return d;
  }

  // Windows checkouts may have CRLF line endings.
  final md = File('../TASKS_JSON_GUIDE.md')
      .readAsStringSync()
      .replaceAll('\r\n', '\n');
  final blocks = RegExp(r'```json\n([\s\S]*?)```')
      .allMatches(md)
      .map((m) => m.group(1)!)
      .where((b) => !b.contains('...'))
      .toList();

  test('the guide has its examples', () {
    expect(blocks.length, 3);
  });

  test('every example imports cleanly', () {
    for (final b in blocks) {
      final p = planImport(b, existing());
      expect(p.errors, isEmpty, reason: b);
      expect(p.isEmpty, isFalse, reason: b);
    }
  });

  test('the full example does what the guide says', () {
    final p = planImport(blocks.last, existing());
    expect(p.count('add'), 4); // 1 milestone + 3 tasks
    expect(p.count('update'), 1); // write-readme
    expect(p.count('delete'), 1);
    final d = existing();
    applyImport(p, d, now);
    expect(d.tasks.firstWhere((t) => t.id == 'write-readme').estimateHours, 1);
  });
}
