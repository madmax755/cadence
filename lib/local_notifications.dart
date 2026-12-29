import 'dart:convert';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'reminders.dart';

class LocalNotifications implements ReminderScheduler {
  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _initializing;

  static const _prefix = 'cadence-reminder:';
  static const _details = NotificationDetails(
    android: AndroidNotificationDetails('habit_reminders', 'Habit reminders'),
    iOS: DarwinNotificationDetails(presentBadge: false),
  );

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  IOSFlutterLocalNotificationsPlugin? get _ios => _plugin
      .resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();

  Future<void> _initialize() async {
    try {
      await (_initializing ??= _setup());
    } catch (_) {
      _initializing = null;
      rethrow;
    }
  }

  Future<void> _setup() async {
    tzdata.initializeTimeZones();
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_habit_reminder'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
          defaultPresentBadge: false,
        ),
      ),
    );
  }

  @override
  Future<bool> requestPermission() async {
    await _initialize();
    return await (_android?.requestNotificationsPermission() ??
            _ios?.requestPermissions(alert: true, sound: true)) ??
        false;
  }

  Future<bool> _permitted() async =>
      await _android?.areNotificationsEnabled() ??
      (await _ios?.checkPermissions())?.isEnabled ??
      false;

  @override
  Future<ReminderStatus> sync(Set<HabitReminder> reminders) async {
    await _initialize();
    final pending = await _plugin.pendingNotificationRequests();
    final permitted = reminders.isEmpty || await _permitted();
    final desired = <String, HabitReminder>{};
    final now = permitted && reminders.isNotEmpty
        ? tz.TZDateTime.now(
            tz.getLocation(
              (await FlutterTimezone.getLocalTimezone()).identifier,
            ),
          )
        : null;
    if (now != null) {
      for (final r in reminders) {
        // The OS queue survives process restarts. Its payload identifies the
        // habit, repeat and time zone without hashing IDs or storing a second list.
        desired['$_prefix${jsonEncode([r.habitId, r.weekday, r.hour, r.minute, r.name, now.location.name])}'] =
            r;
      }
    }

    final occupied = <int>{};
    for (final request in pending) {
      final payload = request.payload;
      if (payload?.startsWith(_prefix) != true ||
          desired.remove(payload) != null) {
        occupied.add(request.id);
      } else {
        await _plugin.cancel(id: request.id);
      }
    }
    var id = 1;
    for (final entry in desired.entries) {
      if (_ios != null && occupied.length >= 64) {
        return ReminderStatus.limitReached;
      }
      while (occupied.contains(id)) {
        id++;
      }
      final r = entry.value;
      await _plugin.zonedSchedule(
        id: id,
        title: 'Time for ${r.name}',
        scheduledDate: nextReminderTime(r, now!),
        notificationDetails: _details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: r.weekday == null
            ? DateTimeComponents.time
            : DateTimeComponents.dayOfWeekAndTime,
        payload: entry.key,
      );
      occupied.add(id++);
    }
    return permitted ? ReminderStatus.ready : ReminderStatus.permissionRequired;
  }
}

tz.TZDateTime nextReminderTime(HabitReminder reminder, tz.TZDateTime now) {
  var day = DateTime.utc(now.year, now.month, now.day);
  final weekday = reminder.weekday;
  if (weekday != null) {
    day = day.add(Duration(days: (weekday - day.weekday) % 7));
  }
  while (true) {
    final candidate = tz.TZDateTime(
      now.location,
      day.year,
      day.month,
      day.day,
      reminder.hour,
      reminder.minute,
    );
    // Keep the requested clock time in the repeat even if it falls in a DST gap.
    if (candidate.isAfter(now) &&
        candidate.day == day.day &&
        candidate.hour == reminder.hour &&
        candidate.minute == reminder.minute) {
      return candidate;
    }
    day = day.add(Duration(days: weekday == null ? 1 : 7));
  }
}
