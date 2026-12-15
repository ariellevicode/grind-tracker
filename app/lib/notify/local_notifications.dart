import 'dart:io';

import 'package:flutter/painting.dart' show Color;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import 'notifier.dart';
import 'plan.dart';

const _amber = Color(0xFFFFB000);

/// Android channels: reminders make a sound, the running timer stays quiet.
const _reminders = AndroidNotificationDetails(
  'reminders',
  'Reminders',
  channelDescription: 'Start nudges, progress checks, streak warnings, debt',
  importance: Importance.high,
  priority: Priority.high,
  icon: 'ic_stat_grind',
  color: _amber,
  category: AndroidNotificationCategory.reminder,
);

const _stillWorking = AndroidNotificationDetails(
  'reminders',
  'Reminders',
  channelDescription: 'Start nudges, progress checks, streak warnings, debt',
  importance: Importance.high,
  priority: Priority.high,
  icon: 'ic_stat_grind',
  color: _amber,
  actions: [
    AndroidNotificationAction(
      'keep',
      'Yes, keep going',
      cancelNotification: true,
    ),
    AndroidNotificationAction(
      'pause',
      'Pause the timer',
      showsUserInterface: true,
      cancelNotification: true,
    ),
  ],
);

/// The phone's notifications through flutter_local_notifications.
class LocalNotifications implements NotificationSink {
  final _plugin = FlutterLocalNotificationsPlugin();

  /// Sets up the plugin. [onTap] gets the action id ('pause') or null for
  /// a plain tap. Returns the response that launched the app, if any.
  Future<NotificationResponse?> init(
    void Function(String? action) onTap,
  ) async {
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_grind'),
        windows: WindowsInitializationSettings(
          appName: 'Grind Tracker',
          appUserModelId: 'GrindTracker.GrindTracker',
          guid: '6f1c2a4e-9b7d-4c35-8e21-3d5a7b9c0f42',
          // Lets an unpackaged app remove its shown notifications.
          groupName: 'Grind Tracker',
        ),
      ),
      onDidReceiveNotificationResponse: (r) => onTap(r.actionId),
    );
    if (Platform.isAndroid) {
      await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
    }
    final launch = await _plugin.getNotificationAppLaunchDetails();
    return launch?.didNotificationLaunchApp == true
        ? launch!.notificationResponse
        : null;
  }

  NotificationDetails _details(PlannedNotification n) => NotificationDetails(
    android: n.kind == 'still' ? _stillWorking : _reminders,
    windows: const WindowsNotificationDetails(),
  );

  @override
  Future<void> schedule(PlannedNotification n) async {
    try {
      await _plugin.zonedSchedule(
        id: n.id,
        title: n.title,
        body: n.body,
        // The plan is in local time; UTC needs no time zone database.
        scheduledDate: tz.TZDateTime.from(n.at.toUtc(), tz.UTC),
        notificationDetails: _details(n),
        // A few minutes late is fine, and it needs no exact-alarm permission.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: n.kind,
      );
    } catch (_) {
      // A refused permission or a closed channel must not break the app.
    }
  }

  @override
  Future<void> cancel(int id) async {
    try {
      await _plugin.cancel(id: id);
    } catch (_) {}
  }

  @override
  Future<void> showNow(PlannedNotification n) async {
    try {
      await _plugin.show(
        id: n.id,
        title: n.title,
        body: n.body,
        notificationDetails: _details(n),
        payload: n.kind,
      );
    } catch (_) {}
  }

  @override
  Future<void> showTimer({
    required DateTime since,
    required String body,
  }) async {
    try {
      await _plugin.show(
        id: timerNotificationId,
        title: 'Timer running',
        body: body,
        payload: 'timer',
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'timer',
            'Running timer',
            channelDescription: 'Shows while the timer runs on this phone',
            importance: Importance.low,
            priority: Priority.low,
            icon: 'ic_stat_grind',
            color: _amber,
            ongoing: true,
            autoCancel: false,
            onlyAlertOnce: true,
            silent: true,
            showWhen: true,
            usesChronometer: true,
            when: since.millisecondsSinceEpoch,
            category: AndroidNotificationCategory.stopwatch,
            actions: const [
              AndroidNotificationAction(
                'pause',
                'Pause',
                showsUserInterface: true,
                cancelNotification: false,
              ),
            ],
          ),
        ),
      );
    } catch (_) {}
  }
}
