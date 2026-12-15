import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../data/json_import.dart';
import 'common.dart';

/// Paste JSON (or open a .json file), see what will change, confirm.
class ImportScreen extends StatefulWidget {
  final AppController controller;
  const ImportScreen({super.key, required this.controller});

  @override
  State<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends State<ImportScreen> {
  final _text = TextEditingController();
  ImportPlan? _plan;

  void _preview() =>
      setState(() => _plan = widget.controller.planJsonImport(_text.text));

  Future<void> _openFile() async {
    final file = await openFile(
      acceptedTypeGroups: [
        const XTypeGroup(label: 'JSON', extensions: ['json']),
      ],
    );
    if (file == null) return;
    _text.text = await file.readAsString();
    _preview();
  }

  @override
  Widget build(BuildContext context) {
    final plan = _plan;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Import tasks')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('import-text'),
                      controller: _text,
                      maxLines: null,
                      expands: true,
                      textAlignVertical: TextAlignVertical.top,
                      style: numStyle(context, size: 13),
                      decoration: const InputDecoration(
                        hintText: 'Paste the JSON here',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (_) => setState(() => _plan = null),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () async {
                          final d = await Clipboard.getData(
                            Clipboard.kTextPlain,
                          );
                          if (d?.text != null) {
                            _text.text = d!.text!;
                            _preview();
                          }
                        },
                        icon: const Icon(Icons.content_paste),
                        label: const Text('Paste'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _openFile,
                        icon: const Icon(Icons.folder_open),
                        label: const Text('Open .json file'),
                      ),
                      FilledButton(
                        key: const Key('preview'),
                        onPressed: _preview,
                        child: const Text('Preview'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: plan == null
                  ? const Text(
                      'Paste or open a file, then Preview to see what changes. Nothing is imported until you confirm.',
                    )
                  : !plan.ok
                  ? ListView(
                      children: [
                        Text(
                          'Nothing was imported. Fix these first:',
                          style: TextStyle(
                            color: scheme.error,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        for (final e in plan.errors)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text('- $e'),
                          ),
                      ],
                    )
                  : _PlanView(
                      plan: plan,
                      onConfirm: () async {
                        await widget.controller.applyJsonImport(plan);
                        if (!context.mounted) return;
                        toast(
                          context,
                          'Imported: ${plan.count('add')} added, ${plan.count('update')} updated, ${plan.count('delete')} deleted.',
                        );
                        Navigator.pop(context);
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlanView extends StatelessWidget {
  final ImportPlan plan;
  final VoidCallback onConfirm;
  const _PlanView({required this.plan, required this.onConfirm});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget line(ImportChange c, String what) {
      final sign = switch (c.kind) {
        'add' => '+',
        'update' => '~',
        'delete' => '-',
        _ => ' ',
      };
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 18,
                  child: Text(sign, style: numStyle(context)),
                ),
                Text(
                  '$what ${c.id}  ',
                  style: numStyle(
                    context,
                    size: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                Expanded(child: AutoDirText(c.title, maxLines: 1)),
              ],
            ),
            if (c.fields.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(left: 18),
                child: Text(
                  'changes: ${c.fields.join(', ')}',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            if (c.note != null)
              Padding(
                padding: const EdgeInsets.only(left: 18),
                child: Text(
                  c.note!,
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${plan.count('add')} added, ${plan.count('update')} updated, ${plan.count('delete')} deleted',
          key: const Key('plan-summary'),
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ListView(
            children: [
              for (final c in plan.milestoneChanges) line(c, 'milestone'),
              for (final c in plan.taskChanges) line(c, 'task'),
              if (plan.isEmpty) const Text('Nothing would change.'),
            ],
          ),
        ),
        FilledButton(
          key: const Key('confirm-import'),
          onPressed: plan.isEmpty ? null : onConfirm,
          child: const Text('Import'),
        ),
      ],
    );
  }
}
