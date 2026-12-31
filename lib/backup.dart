import 'dart:convert';

import 'style.dart'
    show
        Habit,
        Journal,
        allDays,
        defaultDayStartMinutes,
        glyphs,
        keyOf,
        palette;

const _format = 'cadence-backup';
const _version = 1;
typedef _Json = Map<String, dynamic>;

String encodeBackup(Journal journal) => jsonEncode({
  'format': _format,
  'version': _version,
  'journal': journal.data,
});

Journal decodeBackup(String text) {
  final root = jsonDecode(text);
  if (root is! _Json || root['format'] != _format) {
    throw const FormatException('Choose a Cadence backup JSON file.');
  }
  final version = root['version'];
  if (version is! int || version != _version) {
    throw const FormatException('This Cadence backup version is unsupported.');
  }

  final data = root['journal'];
  if (data is! _Json ||
      data['list'] is! bool ||
      data['haptics'] is! bool ||
      data['weeks'] is! int ||
      !const [20, 24, 30].contains(data['weeks']) ||
      (data.containsKey('dayStartMinutes') &&
          !_index(data['dayStartMinutes'], 24 * 60))) {
    throw const FormatException('The backup contains invalid settings.');
  }

  final ids = <String>{};
  final active = _habits(data['habits'], ids);
  final archived = _habits(data['archived'], ids);
  final activeIds = {for (final habit in active) habit.id};
  final checklist = _checklist(data['checklist'], activeIds);
  final featured = data['featured'];
  if (featured != null &&
      (featured is! String || !activeIds.contains(featured))) {
    throw const FormatException(
      'The featured habit is missing from the backup.',
    );
  }

  return Journal(active, checklist: checklist)
    ..archived = archived
    ..featured = featured as String?
    ..list = data['list'] as bool
    ..haptics = data['haptics'] as bool
    ..dayStartMinutes =
        data['dayStartMinutes'] as int? ?? defaultDayStartMinutes
    ..weeks = data['weeks'] as int;
}

Map<String, bool> _checklist(Object? rows, Set<String> activeIds) {
  const invalid = FormatException(
    'The backup contains an invalid widget checklist.',
  );
  if (rows is! List || rows.length != activeIds.length) throw invalid;
  final checklist = <String, bool>{};
  for (final row in rows) {
    if (row is! _Json) throw invalid;
    final id = row['id'];
    final included = row['included'];
    if (id is! String ||
        !activeIds.contains(id) ||
        checklist.containsKey(id) ||
        included is! bool) {
      throw invalid;
    }
    checklist[id] = included;
  }
  return checklist;
}

List<Habit> _habits(Object? rows, Set<String> ids) {
  if (rows is! List) {
    throw const FormatException('The backup is missing a habit list.');
  }
  return [for (final row in rows) _habit(row, ids)];
}

Habit _habit(Object? row, Set<String> ids) {
  if (row is! _Json ||
      !_nonEmpty(row['name']) ||
      !_nonEmpty(row['id']) ||
      !_index(row['icon'], glyphs.length) ||
      !_index(row['color'], palette.length) ||
      !_isDay(row['start']) ||
      row['sample'] is! bool ||
      (row['description'] != null && row['description'] is! String) ||
      !_positiveGoal(row['weeklyGoal']) ||
      !_positiveGoal(row['dailyGoal']) ||
      (row.containsKey('reminderEnabled') && row['reminderEnabled'] is! bool) ||
      (row.containsKey('reminderHour') && !_index(row['reminderHour'], 24)) ||
      (row.containsKey('reminderMinute') &&
          !_index(row['reminderMinute'], 60)) ||
      (row['reminderEnabled'] == true &&
          (!row.containsKey('reminderHour') ||
              !row.containsKey('reminderMinute')))) {
    throw const FormatException('The backup contains an invalid habit.');
  }
  if (!ids.add(row['id'] as String)) {
    throw const FormatException('The backup contains a duplicate habit ID.');
  }

  final days = row['days'];
  final log = row['log'];
  final counts = row['importedCounts'];
  if (days is! List ||
      days.isEmpty ||
      !days.every((day) => day is int && allDays.contains(day)) ||
      log is! List ||
      !log.every(_isDay) ||
      (counts != null &&
          (counts is! _Json ||
              !counts.entries.every(
                (entry) =>
                    _isDay(entry.key) && entry.value is int && entry.value >= 0,
              )))) {
    throw const FormatException(
      'The backup contains an invalid schedule or check-in.',
    );
  }
  return Habit.parse(row);
}

bool _nonEmpty(Object? value) => value is String && value.trim().isNotEmpty;
bool _index(Object? value, int length) =>
    value is int && value >= 0 && value < length;
bool _positiveGoal(Object? value) =>
    value == null || (value is int && value > 0);

final _dayPattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');
bool _isDay(Object? value) {
  if (value is! String || !_dayPattern.hasMatch(value)) return false;
  final date = DateTime.tryParse('${value}T00:00:00Z');
  return date != null && date.year > 0 && keyOf(date) == value;
}
