import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:grind_core/grind_core.dart';

import '../app_controller.dart';
import '../notify/plan.dart';
import 'home_widget.dart';

/// The tray icon's look for a status word.
String trayIconFor(String status, bool running) => switch (status) {
  statusDone => 'done',
  statusAtRisk => 'atrisk',
  statusRest || statusDayOff => 'rest',
  _ => running ? 'running' : 'ontrack',
};

/// The text shown when hovering the tray icon.
String trayTooltip({
  required DayRecord today,
  required int streak,
  required bool running,
  required String status,
}) {
  final goal = today.requiredMinutes > 0
      ? ' of ${dur(today.requiredMinutes)}'
      : '';
  final streakText = streak == 1 ? '1 day' : '$streak days';
  return 'Grind Tracker: ${dur(today.workedMinutes)}$goal today, '
      '$status. Streak $streakText.${running ? ' Timer running.' : ''}';
}

/// Talks to the laptop's tray icon and the start-with-Windows setting,
/// both written in the Windows runner (windows/runner/tray.cpp).
class TrayBridge {
  static const _channel = MethodChannel('grind_tracker/tray');

  final AppController controller;
  final Future<void> Function() onToggle;
  String? _last;

  TrayBridge(this.controller, {required this.onToggle});

  static bool get supported => Platform.isWindows;

  void start() {
    if (!supported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'toggleTimer') await onToggle();
      return null;
    });
    controller.addListener(_push);
    _push();
  }

  void stop() {
    if (!supported) return;
    controller.removeListener(_push);
    _channel.setMethodCallHandler(null);
  }

  void _push() {
    final today = controller.ledger.todayRecord;
    if (today == null) return;
    final now = controller.clock();
    final status = statusFor(
      today,
      now,
      dangerAt: controller.data.appSettings.dangerAt,
      rolloverHour: controller.todaySettings.rolloverHour,
    );
    final args = {
      'icon': trayIconFor(status, controller.running),
      'tooltip': trayTooltip(
        today: today,
        streak: controller.ledger.currentStreak,
        running: controller.running,
        status: status,
      ),
      'running': controller.running,
    };
    final key = jsonEncode(args);
    if (key == _last) return;
    _last = key;
    unawaited(
      _channel.invokeMethod<void>('update', args).catchError((_) => null),
    );
  }

  /// Whether the app starts with Windows (a per-laptop setting).
  static Future<bool> autoStart() async {
    if (!supported) return false;
    try {
      return await _channel.invokeMethod<bool>('getAutoStart') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> setAutoStart(bool on) async {
    if (!supported) return false;
    try {
      return await _channel.invokeMethod<bool>('setAutoStart', on) ?? false;
    } catch (_) {
      return false;
    }
  }
}
