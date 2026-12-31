import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'reminders.dart';

// Local calendar days, encoded as UTC midnights so a day is always 24 hours.
DateTime dayOf(DateTime date) => DateTime.utc(date.year, date.month, date.day);
DateTime shift(DateTime date, int days) => date.add(Duration(days: days));
String keyOf(DateTime date) => date.toIso8601String().substring(0, 10);

const defaultDayStartMinutes = 4 * 60;

DateTime habitDay(
  DateTime localTime, {
  int startMinutes = defaultDayStartMinutes,
}) {
  final date = dayOf(localTime);
  // Compare wall-clock minutes so a daylight-saving jump doesn't move the cutoff.
  return localTime.hour * 60 + localTime.minute < startMinutes
      ? shift(date, -1)
      : date;
}

DateTime today() => habitDay(DateTime.now());

class Habit {
  final String id;
  String name;
  int icon;
  int color;
  Set<int> days;
  final Set<String> log;
  DateTime start;
  bool sample;
  final String? description;
  final int? weeklyGoal;
  final int dailyGoal;
  bool reminderEnabled;
  int reminderHour;
  int reminderMinute;
  // A source snapshot preserves repeated and zero counts. Keeping it separate
  // from the editable log also lets a re-import respect local corrections.
  final Map<String, int> importedCounts;
  int count(DateTime date) {
    if (!done(date)) return 0;
    return max(1, importedCounts[keyOf(date)] ?? 1);
  }

  int weekProgress(DateTime date) => stats(date, date.weekday).hits;
  Habit({
    required this.id,
    required this.name,
    required this.icon,
    required this.color,
    required this.days,
    required this.start,
    Set<String>? log,
    this.sample = false,
    this.description,
    this.dailyGoal = 1,
    this.weeklyGoal,
    this.reminderEnabled = false,
    this.reminderHour = 9,
    this.reminderMinute = 0,
    Map<String, int>? importedCounts,
  }) : log = log ?? {},
       importedCounts = importedCounts ?? {};
  bool done(DateTime d) => log.contains(keyOf(d));
  bool scheduled(DateTime d) =>
      !d.isBefore(start) && (days.contains(d.weekday) || done(d));
  void toggle(DateTime date) {
    if (!log.remove(keyOf(date))) {
      log.add(keyOf(date));
      if (date.isBefore(start)) start = date;
    }
  }

  int streak(DateTime date) {
    int result = 0;
    for (var d = date; !d.isBefore(start); d = shift(d, -1)) {
      if (done(d)) {
        result++;
      } else if (days.contains(d.weekday) && d != date) {
        break;
      }
    }
    return result;
  }

  int best(DateTime date) {
    int longest = 0, run = 0;
    for (var d = start; !d.isAfter(date); d = shift(d, 1)) {
      if (!scheduled(d)) continue;
      run = done(d) ? run + 1 : 0;
      longest = max(longest, run);
    }
    return longest;
  }

  ({int hits, int due}) stats(DateTime end, int window) {
    int hits = 0, due = 0;
    for (int i = 0; i < window; i++) {
      final d = shift(end, -i);
      if (scheduled(d)) due++;
      if (done(d)) hits++;
    }
    return (hits: hits, due: due);
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'icon': icon,
    'color': color,
    'days': days.toList(),
    'start': keyOf(start),
    'log': log.toList(),
    'sample': sample,
    'reminderEnabled': reminderEnabled,
    'reminderHour': reminderHour,
    'reminderMinute': reminderMinute,
    if (description != null) 'description': description,
    if (dailyGoal != 1) 'dailyGoal': dailyGoal,
    if (weeklyGoal != null) 'weeklyGoal': weeklyGoal,
    if (importedCounts.isNotEmpty) 'importedCounts': importedCounts,
  };
  factory Habit.parse(Map<String, dynamic> map) => Habit(
    id: map['id'],
    name: map['name'],
    icon: map['icon'],
    color: map['color'],
    days: Set<int>.from(map['days']),
    start: dayOf(DateTime.parse(map['start'])),
    log: Set<String>.from(map['log']),
    sample: map['sample'] ?? false,
    description: map['description'],
    weeklyGoal: map['weeklyGoal'],
    dailyGoal: map['dailyGoal'] ?? 1,
    reminderEnabled: map['reminderEnabled'] ?? false,
    reminderHour: map['reminderHour'] ?? 9,
    reminderMinute: map['reminderMinute'] ?? 0,
    importedCounts: Map<String, int>.from(map['importedCounts'] ?? {}),
  );
}

const allDays = {1, 2, 3, 4, 5, 6, 7};
const palette = [
  0xff58dfad,
  0xffb094ff,
  0xff60b0ff,
  0xffff9660,
  0xfff184ba,
  0xffffd36b,
  0xff5bdde5,
  0xffff767a,
  0xffb7e575,
  0xff8e9bff,
];

List<Habit> examples(DateTime now) {
  final rng = Random(298);
  return List.generate(6, (i) {
    final habit = Habit(
      id: 'example$i',
      name: [
        'Morning run',
        'Read',
        'Drink water',
        'Workout',
        'Meditate',
        'Journal',
      ][i],
      icon: i,
      color: i,
      days: allDays,
      start: shift(now, -192),
      sample: true,
    );
    final streak = [12, 8, 21, 5, 14, 7][i];
    final completed = [true, false, true, false, true, false][i];
    final frequency = [.67, .56, .79, .47, .63, .53][i];
    for (int j = 0; j <= 192; j++) {
      final day = shift(now, -j);
      final offset = completed ? 0 : 1;
      final add = j <= streak + offset
          ? j >= offset && j < streak + offset
          : rng.nextDouble() <
                frequency +
                    .12 * sin(j / 8 + i) -
                    (day.weekday == 7 ? 0.13 : 0);
      if (add) habit.toggle(day);
    }
    return habit;
  });
}

class Journal extends ChangeNotifier {
  List<Habit> habits;
  List<Habit> archived = [];
  bool list = false;
  String? featured;
  bool haptics = true;
  bool saveError = false;
  final ReminderScheduler? reminderScheduler;
  ReminderStatus reminderStatus = ReminderStatus.ready;
  Set<HabitReminder>? _syncedReminders;
  int weeks = 24;
  int dayStartMinutes = defaultDayStartMinutes;
  final DateTime Function() _localNow;
  late DateTime _lastDay;
  // The checklist has its own stable order. Hidden entries retain their slots.
  Map<String, bool> _checklist;
  Journal(
    this.habits, {
    Map<String, bool>? checklist,
    this.reminderScheduler,
    DateTime Function()? localNow,
  }) : _localNow = localNow ?? DateTime.now,
       _checklist = checklist ?? {for (final h in habits) h.id: true} {
    _lastDay = today;
  }

  DateTime get today => habitDay(_localNow(), startMinutes: dayStartMinutes);

  void refreshDay() {
    final date = today;
    if (_lastDay == date) return;
    _lastDay = date;
    notifyListeners();
  }

  List<Habit> get checklistOrder {
    final remaining = {for (final h in habits) h.id: h};
    return [
      for (final id in _checklist.keys) ?remaining.remove(id),
      ...remaining.values,
    ];
  }

  bool included(String id) => _checklist[id] ?? true;
  List<Habit> get checklist =>
      checklistOrder.where((h) => included(h.id)).toList();

  Future<void> configureChecklist(List<Habit> order, Set<String> hidden) {
    _checklist = {for (final h in order) h.id: !hidden.contains(h.id)};
    return save();
  }

  void _syncChecklist() {
    _checklist = {for (final h in checklistOrder) h.id: included(h.id)};
  }

  static const bridge = MethodChannel('com.maxkendall.cadence/widgets');
  static bool get android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static bool get ios => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  static bool get native => android || ios;
  static const storageKey = 'cadence.v1';

  Habit? get focus =>
      habits.where((h) => h.id == featured).firstOrNull ?? habits.firstOrNull;

  Map<String, dynamic> get data => {
    'habits': habits,
    'archived': archived,
    'checklist': [
      for (final h in checklistOrder) {'id': h.id, 'included': included(h.id)},
    ],
    'featured': focus?.id,
    'list': list,
    'weeks': weeks,
    'haptics': haptics,
    'dayStartMinutes': dayStartMinutes,
  };

  String encode() => jsonEncode({...data, 'palette': palette});
  void restore(String raw) {
    final json = jsonDecode(raw);
    habits = [for (final m in json['habits']) Habit.parse(m)];
    archived = [for (final m in json['archived'] ?? []) Habit.parse(m)];
    _checklist = {
      for (final row in json['checklist'] ?? []) row['id']: row['included'],
    };
    _syncChecklist();
    list = json['list'] ?? false;
    weeks = json['weeks'] ?? 24;
    featured = json['featured'];
    haptics = json['haptics'] ?? true;
    final minutes = json['dayStartMinutes'];
    dayStartMinutes = minutes is int && minutes >= 0 && minutes < 24 * 60
        ? minutes
        : defaultDayStartMinutes;
    _lastDay = today;
    notifyListeners();
  }

  Future<void> load({bool first = false}) async {
    final pending = _writing;
    await pending;
    if (saveError) return;
    final raw = native
        ? await bridge.invokeMethod<String>('read')
        : await SharedPreferencesAsync().getString(storageKey);
    if (pending != _writing) return;
    if (raw != null) {
      if (!first && native) {
        // Only check-ins can be edited outside the app. Preserve references
        // held by open editors and calendars when returning from a widget.
        final updates = <String, Habit>{
          for (final map in jsonDecode(raw)['habits'])
            map['id']: Habit.parse(map),
        };
        for (final h in habits) {
          final other = updates[h.id];
          if (other != null) {
            h.start = other.start;
            h.log
              ..clear()
              ..addAll(other.log);
          }
        }
        notifyListeners();
      } else {
        restore(raw);
      }
    } else if (first) {
      habits = examples(today);
      await save();
      return;
    }
    await refreshReminders();
  }

  Set<HabitReminder> get _reminders => {
    for (final h in habits)
      if (h.reminderEnabled)
        for (final day in <int?>[
          if (setEquals(h.days, allDays)) null else ...h.days,
        ])
          (
            habitId: h.id,
            name: h.name,
            hour: h.reminderHour,
            minute: h.reminderMinute,
            // An after-midnight reminder before the cutoff belongs to the
            // previous habit day, so it fires on the next calendar weekday.
            weekday:
                day != null &&
                    h.reminderHour * 60 + h.reminderMinute < dayStartMinutes
                ? day % 7 + 1
                : day,
          ),
  };

  Future<void> refreshReminders() {
    if (reminderScheduler == null) return Future.value();
    final reminders = _reminders;
    _writing = _writing.then((_) async {
      if (!saveError) await _syncReminders(reminders, force: true);
    });
    return _writing;
  }

  Future<void> _syncReminders(
    Set<HabitReminder> reminders, {
    bool force = false,
  }) async {
    final scheduler = reminderScheduler;
    if (scheduler == null ||
        (!force && setEquals(reminders, _syncedReminders))) {
      return;
    }
    final ReminderStatus status;
    try {
      status = await scheduler.sync(reminders);
      _syncedReminders = reminders;
    } catch (error) {
      debugPrint('Could not schedule Cadence reminders: ${error.runtimeType}');
      _syncedReminders = null;
      _setReminderStatus(ReminderStatus.failed);
      return;
    }
    _setReminderStatus(status);
  }

  void _setReminderStatus(ReminderStatus status) {
    if (reminderStatus == status) return;
    reminderStatus = status;
    notifyListeners();
  }

  Future<void> _writing = Future.value();
  Future<void> save() {
    _syncChecklist();
    _lastDay = today;
    final raw = encode();
    final reminders = _reminders;
    _writing = _writing.then((_) async {
      try {
        await _persist(raw);
        if (saveError) {
          saveError = false;
          notifyListeners();
        }
      } catch (e) {
        saveError = true;
        notifyListeners();
        return;
      }
      await _syncReminders(reminders);
    });
    notifyListeners();
    return _writing;
  }

  Future<bool> replaceWith(Journal replacement) {
    final raw = replacement.encode();
    final operation = _writing.then((_) async {
      try {
        await _persist(raw);
      } catch (_) {
        return false;
      }
      saveError = false;
      restore(raw);
      await _syncReminders(_reminders);
      return true;
    });
    _writing = operation;
    return operation;
  }

  Future<void> _persist(String raw) async {
    if (native) {
      await bridge.invokeMethod('write', raw);
    } else {
      await SharedPreferencesAsync().setString(storageKey, raw);
    }
  }

  void check(Habit h, DateTime d) {
    if (d.isAfter(today)) return;
    if (haptics) HapticFeedback.selectionClick();
    h.toggle(d);
    save();
  }
}
