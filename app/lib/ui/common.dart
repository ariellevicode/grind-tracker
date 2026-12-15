import 'package:grind_core/grind_core.dart';
import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../util/format.dart';

/// Gives every screen the controller and rebuilds it on changes.
class AppScope extends InheritedNotifier<AppController> {
  const AppScope({
    super.key,
    required AppController controller,
    required super.child,
  }) : super(notifier: controller);

  static AppController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

/// Numbers in a monospaced face with tabular figures, so the timer
/// doesn't jiggle. The real fonts come in the design phase.
TextStyle numStyle(
  BuildContext context, {
  double? size,
  FontWeight? weight,
  Color? color,
}) => TextStyle(
  fontFamily: 'monospace',
  fontFamilyFallback: const ['Consolas', 'Courier New'],
  fontFeatures: const [FontFeature.tabularFigures()],
  fontSize: size,
  fontWeight: weight,
  color: color,
);

/// A text field whose direction follows what is typed in it: right to left
/// for Hebrew, left to right for English.
class AutoDirTextField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final int? maxLines;
  final int minLines;
  final bool autofocus;
  final String? Function(String)? validator;

  const AutoDirTextField({
    super.key,
    required this.controller,
    required this.label,
    this.maxLines = 1,
    this.minLines = 1,
    this.autofocus = false,
    this.validator,
  });

  @override
  State<AutoDirTextField> createState() => _AutoDirTextFieldState();
}

class _AutoDirTextFieldState extends State<AutoDirTextField> {
  late TextDirection _dir = autoDirection(widget.controller.text);

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_update);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_update);
    super.dispose();
  }

  void _update() {
    final d = autoDirection(widget.controller.text);
    if (d != _dir) setState(() => _dir = d);
  }

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: widget.controller,
    textDirection: _dir,
    maxLines: widget.maxLines,
    minLines: widget.minLines,
    autofocus: widget.autofocus,
    decoration: InputDecoration(
      labelText: widget.label,
      border: const OutlineInputBorder(),
      isDense: true,
    ),
    validator: widget.validator == null
        ? null
        : (v) => widget.validator!(v ?? ''),
  );
}

/// Text shown in its own direction.
class AutoDirText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final int? maxLines;

  /// Take the direction from this text instead (for "Label: value" lines).
  final String? directionFrom;
  const AutoDirText(
    this.text, {
    super.key,
    this.style,
    this.maxLines,
    this.directionFrom,
  });

  @override
  Widget build(BuildContext context) => Text(
    text,
    textDirection: autoDirection(directionFrom ?? text),
    style: style,
    maxLines: maxLines,
    overflow: maxLines == null ? null : TextOverflow.ellipsis,
  );
}

/// A titled block on a screen.
class Panel extends StatelessWidget {
  final String? title;
  final Widget child;
  final Widget? trailing;
  const Panel({super.key, this.title, required this.child, this.trailing});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainer,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title!.toUpperCase(),
                        style: TextStyle(
                          fontSize: 11,
                          letterSpacing: 1.2,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    ?trailing,
                  ],
                ),
              ),
            child,
          ],
        ),
      ),
    );
  }
}

String stateLabel(DayState s) => switch (s) {
  DayState.productive => 'productive',
  DayState.saved => 'saved',
  DayState.covered => 'covered',
  DayState.bought => 'day off',
  DayState.missed => 'missed',
  DayState.rest => 'rest day',
  DayState.debtPending => 'missed, debt open',
  DayState.awaitingChoice => 'short, waiting for you',
  DayState.inProgress => 'today',
};

Future<bool> confirm(
  BuildContext context,
  String title,
  String body, {
  String yes = 'OK',
}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(yes)),
      ],
    ),
  );
  return r ?? false;
}

void toast(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

String hmSigned(int minutes) => hm(minutes, signed: true);
