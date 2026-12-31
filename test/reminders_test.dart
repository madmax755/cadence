import 'dart:convert';

import 'package:cadence/backup.dart';
import 'package:cadence/editor.dart';
import 'package:cadence/habitkit.dart';
import 'package:cadence/local_notifications.dart';
import 'package:cadence/reminders.dart';
import 'package:cadence/style.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

class FakeNotifications implements ReminderScheduler {
  Set<HabitReminder> pending = {};
  int updates = 0;
  int permissionRequests = 0;
  bool grantPermission = true;

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return grantPermission;
  }

  @override
  Future<ReminderStatus> sync(Set<HabitReminder> reminders) async {
    updates++;
    pending = Set.of(reminders);
    return ReminderStatus.ready;
  }
}

Habit _run() => Habit(
  id: 'run',
  name: 'Morning run',
  icon: 0,
  color: 0,
  days: allDays,
  start: DateTime.utc(2024),
  reminderEnabled: true,
  reminderHour: 7,
  reminderMinute: 35,
);

void main() {
  setUp(() {
    final prior = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    addTearDown(() {
      SharedPreferencesAsyncPlatform.instance = prior;
    });
  });

  void storageTest(String description, Future<void> Function() body) {
    test(description, () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      try {
        await body();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  storageTest(
    'A reminder before the cutoff moves to the next calendar weekday',
    () async {
      final run = _run()
        ..days = {DateTime.sunday}
        ..reminderHour = 2;
      final notifications = FakeNotifications();
      final journal = Journal([run], reminderScheduler: notifications);
      await journal.save();
      expect(notifications.pending.single.weekday, DateTime.monday);
      expect(notifications.pending.single.hour, 2);

      journal.dayStartMinutes = 0;
      await journal.save();
      expect(notifications.pending.single.weekday, DateTime.sunday);
    },
  );

  storageTest(
    'A saved reminder reloads and schedules without asking permission',
    () async {
      await Journal([_run()]).save();
      final notifications = FakeNotifications();
      final journal = Journal([], reminderScheduler: notifications);
      await journal.load(first: true);

      final saved = journal.habits.single;
      expect(saved.reminderEnabled, isTrue);
      expect(saved.reminderHour, 7);
      expect(saved.reminderMinute, 35);
      expect(notifications.pending.single, (
        habitId: 'run',
        name: 'Morning run',
        hour: 7,
        minute: 35,
        weekday: null,
      ));
      expect(notifications.permissionRequests, 0);
    },
  );

  storageTest(
    'Edit, archive, restore, delete and backup replacement reconcile reminders',
    () async {
      final run = _run();
      final notifications = FakeNotifications();
      final journal = Journal([run], reminderScheduler: notifications);
      await journal.save();

      run.log.add('2026-12-28');
      await journal.save();
      expect(notifications.updates, 1);

      run
        ..name = 'Trail run'
        ..days = {DateTime.monday, DateTime.thursday}
        ..reminderMinute = 10;
      await journal.save();
      expect(
        notifications.pending.map((r) => r.weekday),
        unorderedEquals([1, 4]),
      );
      expect(
        notifications.pending.every(
          (r) => r.name == 'Trail run' && r.minute == 10,
        ),
        isTrue,
      );

      journal.archived.add(journal.habits.removeLast());
      await journal.save();
      expect(notifications.pending, isEmpty);

      journal.habits.add(journal.archived.removeLast());
      await journal.save();
      expect(notifications.pending, hasLength(2));

      journal.habits.clear();
      await journal.save();
      expect(notifications.pending, isEmpty);

      final backup = decodeBackup(
        encodeBackup(
          Journal([run])
            ..archived = [
              Habit.parse({...run.toJson(), 'id': 'archived'}),
            ],
        ),
      );
      expect(await journal.replaceWith(backup), isTrue);
      expect(notifications.pending, hasLength(2));
      expect(notifications.pending.every((r) => r.habitId == 'run'), isTrue);
      expect(notifications.permissionRequests, 0);
    },
  );

  storageTest(
    'HabitKit import defaults reminders to off and keeps Cadence edits',
    () async {
      final import = HabitKitImport.parse(
        jsonEncode({
          'formatVersion': 2,
          'habits': [
            {'id': 'read', 'name': 'Read', 'createdAt': '2025-01-01T00:00:00Z'},
          ],
          'completions': [],
          'reminders': [{}],
        }),
      );
      final notifications = FakeNotifications();
      final journal = Journal([], reminderScheduler: notifications);
      import.merge(journal, removeExamples: false);
      await journal.save();
      expect(notifications.pending, isEmpty);

      journal.habits.single.reminderEnabled = true;
      await journal.save();
      import.merge(journal, removeExamples: false);
      await journal.save();
      expect(notifications.pending.single.habitId, 'habitkit:read');
      expect(notifications.permissionRequests, 0);
    },
  );

  test(
    'Next recurrence uses local wall time across the daylight-saving gap',
    () {
      tzdata.initializeTimeZones();
      final zone = tz.getLocation('America/New_York');
      const reminder = (
        habitId: 'run',
        name: 'Run',
        hour: 2,
        minute: 30,
        weekday: null,
      );
      final beforeGap = tz.TZDateTime(zone, 2026, 3, 7, 17);
      expect(
        nextReminderTime(reminder, beforeGap),
        tz.TZDateTime(zone, 2026, 3, 9, 2, 30),
      );
      expect(
        nextReminderTime((
          habitId: 'run',
          name: 'Run',
          hour: 2,
          minute: 30,
          weekday: DateTime.sunday,
        ), beforeGap),
        tz.TZDateTime(zone, 2026, 3, 15, 2, 30),
      );
    },
  );

  testWidgets(
    'The editor requests permission on enable and opens the time picker',
    (tester) async {
      final notifications = FakeNotifications()..grantPermission = false;
      final journal = Journal([
        _run()..reminderEnabled = false,
      ], reminderScheduler: notifications);
      final habit = journal.habits.single;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: Editor(journal, habit: habit)),
        ),
      );
      expect(notifications.permissionRequests, 0);
      final toggle = find.text('Daily reminder');
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(notifications.permissionRequests, 1);
      expect(
        find.textContaining('Allow Cadence notifications'),
        findsOneWidget,
      );
      expect(notifications.pending, isEmpty);

      notifications.grantPermission = true;
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(notifications.permissionRequests, 2);
      final time = find.textContaining('Reminder time');
      await tester.ensureVisible(time);
      await tester.tap(time);
      await tester.pumpAndSettle();
      expect(find.byType(TimePickerDialog), findsOneWidget);
    },
  );
}
