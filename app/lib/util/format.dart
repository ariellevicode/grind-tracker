import 'package:grind_core/grind_core.dart';
import 'package:material_ui/material_ui.dart';

/// "6h 05m", "45m", "-1h 20m".
String hm(int minutes, {bool signed = false}) {
  final neg = minutes < 0;
  final m = minutes.abs();
  final h = m ~/ 60;
  final r = m % 60;
  final body = h > 0 ? '${h}h ${r.toString().padLeft(2, '0')}m' : '${r}m';
  if (neg) return '-$body';
  return signed ? '+$body' : body;
}

/// "01:23:45".
String clock(Duration d) {
  final s = d.inSeconds < 0 ? 0 : d.inSeconds;
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(s ~/ 3600)}:${two((s % 3600) ~/ 60)}:${two(s % 60)}';
}

String hhmm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// "2.5" for hours, trailing ".0" dropped.
String hours(double h) {
  final s = h.toStringAsFixed(1);
  return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
}

const weekdayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String dayLabel(Day d) => '${weekdayNames[d.weekday - 1]} $d';

/// Text direction from the first letter that has one: right to left for
/// Hebrew (and Arabic), left to right otherwise.
TextDirection autoDirection(
  String text, {
  TextDirection fallback = TextDirection.ltr,
}) {
  for (final r in text.runes) {
    if ((r >= 0x0590 && r <= 0x08FF) ||
        (r >= 0xFB1D && r <= 0xFDFF) ||
        (r >= 0xFE70 && r <= 0xFEFF)) {
      return TextDirection.rtl;
    }
    if ((r >= 0x41 && r <= 0x5A) ||
        (r >= 0x61 && r <= 0x7A) ||
        (r >= 0xC0 && r <= 0x24F)) {
      return TextDirection.ltr;
    }
  }
  return fallback;
}
