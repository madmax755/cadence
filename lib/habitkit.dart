import 'dart:convert';
import 'dart:math';

import 'model.dart';

const _icons = {
  'apple': 11,
  'book': 1,
  'dumbbell': 3,
  'bed': 20,
  'capsules': 21,
  'bone': 22,
  'teeth': 23,
  'activity': 24,
  'wallet': 25,
  'laptop': 26,
  'utensils': 27,
  'bar_chart': 28,
  'twitter': 29,
};
const _colors = {
  'cyan': 6,
  'red': 7,
  'green': 8,
  'sky': 2,
  'orange': 3,
  'emerald': 0,
  'teal': 0,
  'blue': 2,
  'gray': 9,
  'indigo': 9,
  'violet': 1,
  'purple': 1,
  'yellow': 5,
  'pink': 4,
  'rose': 4,
};

typedef _Row = Map<String, dynamic>;

/// Dates in HabitKit v2 can be UTC instants corresponding to midnight
/// somewhere else. Use the offset from that record, never the device's zone.
DateTime _localDay(dynamic raw, [dynamic offset = 0]) {
  if (raw is! String ||
      offset is! int ||
      offset.abs() > 14 * 60 ||
      !RegExp(r'^\d{4}-\d{2}-\d{2}(?:T|$)').hasMatch(raw)) {
    throw const FormatException('Invalid HabitKit date or offset.');
  }
  final day = DateTime.tryParse('${raw.substring(0, 10)}T00:00:00Z');
  if (day == null ||
      day.year < 1900 ||
      day.year > 2200 ||
      keyOf(day) != raw.substring(0, 10)) {
    throw const FormatException('Invalid HabitKit calendar date.');
  }
  if (raw.length == 10) return day;
  final time = DateTime.tryParse(raw);
  if (time == null) throw const FormatException('Invalid timestamp.');
  if (!time.isUtc) return day;
  return dayOf(time.add(Duration(minutes: offset)));
}

String _text(dynamic value) {
  if (value is! String || value.trim().isEmpty) {
    throw const FormatException('Missing habit name or identifier.');
  }
  return value.trim();
}

List<_Row> _rows(dynamic value) {
  if (value is! List || !value.every((v) => v is _Row)) {
    throw const FormatException('Invalid HabitKit records.');
  }
  return value.cast<_Row>();
}

class HabitKitImport {
  final List<Habit> active, archived;
  final int reminders;
  HabitKitImport._(this.active, this.archived, this.reminders);
  Iterable<Habit> get all => active.followedBy(archived);
  int get days => all.fold(0, (n, h) => n + h.log.length);
  int get records => all.fold(0, (n, h) => n + h.importedCounts.length);

  factory HabitKitImport.parse(String text) {
    final root = jsonDecode(text);
    if (root is! _Row || root['formatVersion'] != 2) {
      throw const FormatException('Choose a HabitKit version 2 JSON export.');
    }
    final source = _rows(root['habits']);
    if (source.isEmpty) {
      throw const FormatException('This export has no habits.');
    }
    final current = <_Row>[];
    for (final row in _rows(root['intervals'] ?? [])) {
      if (row['endDate'] == null) current.add(row);
    }
    final intervals = {for (final row in current) _text(row['habitId']): row};
    final byId = <String, Habit>{};
    final active = <Habit>[], archived = <Habit>[];
    final order = <String, int>{};
    for (final row in source) {
      final id = _text(row['id']);
      if (byId.containsKey(id)) {
        throw const FormatException('Duplicate habit identifier.');
      }
      if (row['isInverse'] == true) {
        throw const FormatException('Inverse habits are not supported.');
      }
      final interval = intervals[id];
      final int daily = interval?['requiredNumberOfCompletionsPerDay'] ?? 1;
      final int? weekly = interval?['type'] == 'week'
          ? interval!['requiredNumberOfCompletions']
          : null;
      if (daily < 1 || (weekly != null && weekly < 1)) {
        throw const FormatException('Invalid habit goal.');
      }
      final h = Habit(
        id: 'habitkit:$id',
        name: _text(row['name']),
        description: row['description'],
        days: allDays,
        start: _localDay(row['createdAt']),
        dailyGoal: daily,
        weeklyGoal: weekly,
        color: _colors[row['color']] ?? byId.length % palette.length,
        icon: _icons[row['icon']] ?? 16,
      );
      byId[id] = h;
      order[h.id] = row['orderIndex'] ?? byId.length;
      (row['archived'] == true ? archived : active).add(h);
    }
    active.sort((a, b) => order[a.id]!.compareTo(order[b.id]!));
    for (final row in _rows(root['completions'])) {
      final h = byId[_text(row['habitId'])];
      final count = row['amountOfCompletions'];
      if (h == null || count is! int || count < 0) {
        throw const FormatException('Invalid completion record.');
      }
      final date = _localDay(row['date'], row['timezoneOffsetInMinutes'] ?? 0);
      final key = keyOf(date);
      h.importedCounts[key] = max(count, h.importedCounts[key] ?? 0);
      if (count > 0) h.log.add(key);
      if (date.isBefore(h.start)) h.start = date;
    }
    return HabitKitImport._(
      active,
      archived,
      _rows(root['reminders'] ?? []).length,
    );
  }

  /// Match by stable source ID, including archived habits. Never match by
  /// display name, or overwrite edits, local order or archive decisions.
  void merge(Journal store, {required bool removeExamples}) {
    if (removeExamples) store.habits.removeWhere((h) => h.sample);
    final existing = {
      for (final h in [...store.habits, ...store.archived]) h.id: h,
    };
    void add(List<Habit> incoming, List<Habit> target) {
      for (final h in incoming) {
        final saved = existing[h.id];
        if (saved == null) {
          target.add(Habit.parse(h.toJson()));
          continue;
        }
        if (h.start.isBefore(saved.start)) saved.start = h.start;
        for (final entry in h.importedCounts.entries) {
          final old = saved.importedCounts[entry.key];
          if (old == null || entry.value > old) {
            saved.importedCounts[entry.key] = entry.value;
            if (entry.value > 0) saved.log.add(entry.key);
          }
        }
      }
    }

    add(active, store.habits);
    add(archived, store.archived);
  }
}
