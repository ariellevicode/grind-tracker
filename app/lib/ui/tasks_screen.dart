import 'package:grind_core/grind_core.dart';
import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../data/models.dart';
import '../util/format.dart';
import 'common.dart';

class TasksScreen extends StatefulWidget {
  const TasksScreen({super.key});

  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  /// Statuses shown. All three by default.
  final Set<TaskStatus> _filter = {...TaskStatus.values};

  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    final milestones = c.milestones;
    final filtered = _filter.length != TaskStatus.values.length;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SegmentedButton<TaskStatus>(
                showSelectedIcon: false,
                multiSelectionEnabled: true,
                emptySelectionAllowed: false,
                segments: const [
                  ButtonSegment(value: TaskStatus.todo, label: Text('To do')),
                  ButtonSegment(value: TaskStatus.doing, label: Text('Doing')),
                  ButtonSegment(value: TaskStatus.done, label: Text('Done')),
                ],
                selected: _filter,
                onSelectionChanged: (s) => setState(
                  () => _filter
                    ..clear()
                    ..addAll(s),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton.icon(
                    key: const Key('add-milestone'),
                    onPressed: () => _editMilestone(context, c, null),
                    icon: const Icon(Icons.add),
                    label: const Text('Milestone'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    key: const Key('add-task'),
                    onPressed: () => _newTask(context, c),
                    icon: const Icon(Icons.add),
                    label: const Text('Task'),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (filtered)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Drag to reorder works with all three filters on.',
                style: TextStyle(fontSize: 12),
              ),
            ),
          ),
        Expanded(
          child: milestones.isEmpty
              ? const Center(
                  child: Text(
                    'No milestones yet. Add one, or import a batch of tasks in Settings.',
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    for (final m in milestones) ...[
                      _MilestoneHeader(
                        milestone: m,
                        controller: c,
                        onEdit: () => _editMilestone(context, c, m),
                      ),
                      _MilestoneTasks(
                        milestone: m,
                        controller: c,
                        filter: _filter,
                        reorderable: !filtered,
                      ),
                      const SizedBox(height: 16),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  Future<void> _newTask(BuildContext context, AppController c) async {
    var ms = c.milestones;
    if (ms.isEmpty) {
      toast(context, 'Add a milestone first.');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (_) =>
          TaskEditor(controller: c, task: c.newTask(ms.first.id), isNew: true),
    );
  }

  Future<void> _editMilestone(
    BuildContext context,
    AppController c,
    Milestone? m,
  ) async {
    final ctrl = TextEditingController(text: m?.title ?? '');
    final result = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(m == null ? 'New milestone' : 'Edit milestone'),
        content: SizedBox(
          width: 360,
          child: AutoDirTextField(
            controller: ctrl,
            label: 'Title',
            autofocus: true,
          ),
        ),
        actions: [
          if (m != null)
            TextButton(
              onPressed: () => Navigator.pop(d, '\u0000delete'),
              child: const Text('Delete'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(d),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (result == null || result.isEmpty) return;
    if (result == '\u0000delete') {
      final ok = await c.deleteMilestone(m!.id);
      if (!ok && context.mounted) {
        toast(context, 'Move or delete its tasks first.');
      }
    } else if (m == null) {
      await c.addMilestone(result);
    } else {
      await c.renameMilestone(m.id, result);
    }
  }
}

class _MilestoneHeader extends StatelessWidget {
  final Milestone milestone;
  final AppController controller;
  final VoidCallback onEdit;
  const _MilestoneHeader({
    required this.milestone,
    required this.controller,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final tasks = controller.tasksIn(milestone.id);
    final done = tasks.where((t) => t.status == TaskStatus.done).length;
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: AutoDirText(
            milestone.title,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(width: 16),
        Text(
          '$done / ${tasks.length}',
          style: numStyle(context, size: 13, color: scheme.onSurfaceVariant),
        ),
        IconButton(
          tooltip: 'Move up',
          iconSize: 18,
          onPressed: () => controller.moveMilestone(milestone.id, -1),
          icon: const Icon(Icons.arrow_upward),
        ),
        IconButton(
          tooltip: 'Move down',
          iconSize: 18,
          onPressed: () => controller.moveMilestone(milestone.id, 1),
          icon: const Icon(Icons.arrow_downward),
        ),
        IconButton(
          tooltip: 'Edit milestone',
          iconSize: 18,
          onPressed: onEdit,
          icon: const Icon(Icons.edit_outlined),
        ),
      ],
    );
  }
}

class _MilestoneTasks extends StatelessWidget {
  final Milestone milestone;
  final AppController controller;
  final Set<TaskStatus> filter;
  final bool reorderable;
  const _MilestoneTasks({
    required this.milestone,
    required this.controller,
    required this.filter,
    required this.reorderable,
  });

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final tasks = c
        .tasksIn(milestone.id)
        .where((t) => filter.contains(t.status))
        .toList();
    if (tasks.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(8),
        child: Text('No tasks here.'),
      );
    }
    final rows = [
      for (var i = 0; i < tasks.length; i++)
        _TaskRow(
          key: ValueKey(tasks[i].id),
          task: tasks[i],
          controller: c,
          index: i,
          draggable: reorderable,
        ),
    ];
    if (!reorderable) return Column(children: rows);
    return ReorderableListView(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      onReorderItem: (a, b) => c.reorderTask(milestone.id, a, b),
      children: rows,
    );
  }
}

class _TaskRow extends StatelessWidget {
  final TaskItem task;
  final AppController controller;
  final int index;
  final bool draggable;
  const _TaskRow({
    super.key,
    required this.task,
    required this.controller,
    required this.index,
    required this.draggable,
  });

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final t = task;
    final scheme = Theme.of(context).colorScheme;
    final spent = c.minutesOnTask(t.id) / 60;
    final isNext = c.nextUp?.id == t.id;
    final narrow = MediaQuery.sizeOf(context).width < 640;
    final dates = [
      if (t.plannedDate != null) dayLabel(t.plannedDate!),
      if (t.status == TaskStatus.done && t.doneAt != null)
        'done ${Day(t.doneAt!.year, t.doneAt!.month, t.doneAt!.day)}',
    ];
    final dateStyle = numStyle(
      context,
      size: 12,
      color: scheme.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Material(
        color: scheme.surfaceContainer,
        shape: Border(
          left: BorderSide(
            color: isNext ? scheme.primary : scheme.outlineVariant,
            width: 3,
          ),
        ),
        child: Row(
          children: [
            if (draggable)
              ReorderableDragStartListener(
                index: index,
                child: const Padding(
                  padding: EdgeInsets.all(8),
                  child: Icon(Icons.drag_indicator, size: 18),
                ),
              )
            else
              const SizedBox(width: 12),
            _StatusButton(task: t, controller: c),
            const SizedBox(width: 8),
            Expanded(
              child: InkWell(
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (_) => TaskEditor(controller: c, task: t.copy()),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AutoDirText(
                        t.title,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          decoration: t.status == TaskStatus.done
                              ? TextDecoration.lineThrough
                              : null,
                          color: t.status == TaskStatus.done
                              ? scheme.onSurfaceVariant
                              : null,
                        ),
                      ),
                      if (t.doneWhen.isNotEmpty)
                        AutoDirText(
                          'Done when: ${t.doneWhen}',
                          directionFrom: t.doneWhen,
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      // On a phone the dates go under the title.
                      if (narrow && dates.isNotEmpty)
                        Text(dates.join('  '), style: dateStyle),
                    ],
                  ),
                ),
              ),
            ),
            if (!narrow)
              for (final d in dates)
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Text(d, style: dateStyle),
                ),
            SizedBox(
              width: narrow ? 76 : 90,
              child: Text(
                '${hours(spent)}${t.estimateHours != null ? ' / ${hours(t.estimateHours!)}' : ''} h',
                textAlign: TextAlign.right,
                style: numStyle(
                  context,
                  size: 13,
                  color: t.estimateHours != null && spent > t.estimateHours!
                      ? scheme.error
                      : null,
                ),
              ),
            ),
            const SizedBox(width: 12),
          ],
        ),
      ),
    );
  }
}

class _StatusButton extends StatelessWidget {
  final TaskItem task;
  final AppController controller;
  const _StatusButton({required this.task, required this.controller});

  @override
  Widget build(BuildContext context) {
    final icon = switch (task.status) {
      TaskStatus.todo => Icons.radio_button_unchecked,
      TaskStatus.doing => Icons.timelapse,
      TaskStatus.done => Icons.check_circle_outline,
    };
    return PopupMenuButton<TaskStatus>(
      tooltip: 'Status: ${task.status.name}',
      icon: Icon(icon, size: 20),
      onSelected: (s) => setStatusWithConfirm(context, controller, task, s),
      itemBuilder: (_) => [
        for (final s in TaskStatus.values)
          PopupMenuItem(
            value: s,
            enabled: s != task.status,
            child: Text(s.name),
          ),
      ],
    );
  }
}

/// Marking done asks first.
Future<void> setStatusWithConfirm(
  BuildContext context,
  AppController c,
  TaskItem t,
  TaskStatus s,
) async {
  if (s == TaskStatus.done) {
    final ok = await confirm(
      context,
      'Mark as done?',
      t.doneWhen.isEmpty ? t.title : '${t.title}\n\nDone when: ${t.doneWhen}',
      yes: 'Mark done',
    );
    if (!ok) return;
  }
  await c.setStatus(t.id, s);
}

class TaskEditor extends StatefulWidget {
  final AppController controller;
  final TaskItem task;
  final bool isNew;
  const TaskEditor({
    super.key,
    required this.controller,
    required this.task,
    this.isNew = false,
  });

  @override
  State<TaskEditor> createState() => _TaskEditorState();
}

class _TaskEditorState extends State<TaskEditor> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.task.title);
  late final _desc = TextEditingController(text: widget.task.description);
  late final _doneWhen = TextEditingController(text: widget.task.doneWhen);
  late final _notes = TextEditingController(text: widget.task.notes);
  late final _estimate = TextEditingController(
    text: widget.task.estimateHours == null
        ? ''
        : hours(widget.task.estimateHours!),
  );
  late String _milestone = widget.task.milestone;
  late TaskStatus _status = widget.task.status;
  late Day? _planned = widget.task.plannedDate;

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return AlertDialog(
      title: Text(widget.isNew ? 'New task' : 'Edit task'),
      content: SizedBox(
        width: 520,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AutoDirTextField(
                  key: const Key('task-title'),
                  controller: _title,
                  label: 'Title',
                  autofocus: widget.isNew,
                  validator: (v) =>
                      v.trim().isEmpty ? 'A title is needed' : null,
                ),
                const SizedBox(height: 10),
                AutoDirTextField(
                  controller: _desc,
                  label: 'Description',
                  maxLines: 4,
                  minLines: 2,
                ),
                const SizedBox(height: 10),
                AutoDirTextField(
                  controller: _doneWhen,
                  label: 'Done when (the check that proves it)',
                  maxLines: 3,
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _milestone,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Milestone',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: [
                          for (final m in c.milestones)
                            DropdownMenuItem(
                              value: m.id,
                              child: AutoDirText(m.title, maxLines: 1),
                            ),
                        ],
                        onChanged: (v) => setState(() => _milestone = v!),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 120,
                      child: TextFormField(
                        controller: _estimate,
                        decoration: const InputDecoration(
                          labelText: 'Estimate (h)',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) return null;
                          final x = double.tryParse(v.trim());
                          return x == null || x < 0 ? 'Hours' : null;
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<TaskStatus>(
                        initialValue: _status,
                        decoration: const InputDecoration(
                          labelText: 'Status',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: [
                          for (final s in TaskStatus.values)
                            DropdownMenuItem(value: s, child: Text(s.name)),
                        ],
                        onChanged: (v) => setState(() => _status = v!),
                      ),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton(
                      onPressed: () async {
                        final now = c.clock();
                        final init = _planned == null
                            ? DateTime(now.year, now.month, now.day)
                            : DateTime(
                                _planned!.year,
                                _planned!.month,
                                _planned!.day,
                              );
                        final d = await showDatePicker(
                          context: context,
                          initialDate: init,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2100),
                        );
                        if (d != null) {
                          setState(
                            () => _planned = Day(d.year, d.month, d.day),
                          );
                        }
                      },
                      child: Text(
                        _planned == null ? 'Planned date' : 'Planned $_planned',
                      ),
                    ),
                    if (_planned != null)
                      IconButton(
                        onPressed: () => setState(() => _planned = null),
                        icon: const Icon(Icons.close),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                AutoDirTextField(
                  controller: _notes,
                  label: 'Notes',
                  maxLines: 4,
                  minLines: 2,
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        if (!widget.isNew)
          TextButton(
            onPressed: () async {
              final ok = await confirm(
                context,
                'Delete this task?',
                widget.task.title,
                yes: 'Delete',
              );
              if (!ok || !context.mounted) return;
              await c.deleteTask(widget.task.id);
              if (context.mounted) Navigator.pop(context);
            },
            child: const Text('Delete'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('task-save'),
          onPressed: () async {
            if (!_form.currentState!.validate()) return;
            final t = widget.task;
            final wasDone = c.taskById(t.id)?.status == TaskStatus.done;
            if (_status == TaskStatus.done && !wasDone) {
              final ok = await confirm(
                context,
                'Mark as done?',
                _title.text.trim(),
                yes: 'Mark done',
              );
              if (!ok || !context.mounted) return;
            }
            t.title = _title.text.trim();
            t.description = _desc.text.trim();
            t.doneWhen = _doneWhen.text.trim();
            t.notes = _notes.text.trim();
            t.milestone = _milestone;
            t.plannedDate = _planned;
            t.estimateHours = _estimate.text.trim().isEmpty
                ? null
                : double.parse(_estimate.text.trim());
            if (_status != t.status) {
              t.doneAt = _status == TaskStatus.done ? c.clock() : null;
              t.status = _status;
            }
            await c.saveTask(t);
            if (context.mounted) Navigator.pop(context);
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
