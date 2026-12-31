import 'dart:convert';

import 'package:cadence/backup.dart';
import 'package:cadence/main.dart';
import 'package:cadence/model.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show SizedBox;

void main() {
  final start = DateTime.utc(2024, 2, 28);

  Habit habit(String id, String name) => Habit(
    id: id,
    name: name,
    icon: 29,
    color: 8,
    days: {3, 4},
    start: start,
    log: {'2024-02-29'},
    sample: id == 'example',
    reminderEnabled: id != 'example',
    reminderHour: 6,
    reminderMinute: 45,
    description: 'My café routine',
    dailyGoal: 2,
    weeklyGoal: 3,
    importedCounts: {'2024-02-28': 0, '2024-02-29': 3},
  );

  test('A backup round-trips journal data, including an empty journal', () {
    final journal =
        Journal(
            [habit('example', 'Read'), habit('2', 'Walk')],
            checklist: {'2': true, 'example': false},
          )
          ..archived = [habit('habitkit:3', 'Stretch')]
          ..featured = '2'
          ..list = true
          ..weeks = 30
          ..dayStartMinutes = 375
          ..haptics = false;

    final content = encodeBackup(journal);
    final root = jsonDecode(content) as Map<String, dynamic>;
    expect(root['format'], 'cadence-backup');
    expect(root['version'], 1);
    final restored = decodeBackup(content);
    expect(restored.encode(), journal.encode());
    expect(restored.checklistOrder.map((h) => h.id), ['2', 'example']);
    expect(restored.checklist.map((h) => h.id), ['2']);
    expect(restored.habits.last.reminderEnabled, isTrue);
    expect(restored.habits.last.reminderHour, 6);
    expect(restored.habits.last.reminderMinute, 45);
    expect(restored.archived.single.reminderEnabled, isTrue);
    expect(decodeBackup(encodeBackup(Journal([]))).habits, isEmpty);
  });

  test('Older backups default to a 4 a.m. start with reminders off', () {
    final root = jsonDecode(encodeBackup(Journal([habit('one', 'Read')])));
    root['journal'].remove('dayStartMinutes');
    (root['journal']['habits'][0] as Map)
      ..remove('reminderEnabled')
      ..remove('reminderHour')
      ..remove('reminderMinute');
    final journal = decodeBackup(jsonEncode(root));
    expect(journal.dayStartMinutes, defaultDayStartMinutes);
    final restored = journal.habits.single;
    expect(restored.reminderEnabled, isFalse);
    expect(restored.reminderHour, 9);
    expect(restored.reminderMinute, 0);
  });

  test('Backup validation checks settings, schedules, dates and IDs', () {
    final backup = encodeBackup(Journal([habit('one', 'Read')]));
    for (final change in <void Function(Map<String, dynamic>)>[
      (root) => root['version'] = 2,
      (root) => root['journal']['weeks'] = 100,
      (root) => root['journal']['dayStartMinutes'] = 1440,
      (root) => root['journal']['dayStartMinutes'] = -1,
      (root) => root['journal']['habits'][0]['icon'] = -1,
      (root) => root['journal']['habits'][0]['color'] = 99,
      (root) => root['journal']['habits'][0]['days'] = [8],
      (root) => root['journal']['habits'][0]['reminderEnabled'] = 'true',
      (root) => root['journal']['habits'][0]['reminderHour'] = 24,
      (root) => root['journal']['habits'][0]['reminderMinute'] = -1,
      (root) => root['journal']['habits'][0].remove('reminderMinute'),
      (root) => root['journal']['habits'][0]['log'] = ['2024-02-30'],
      (root) =>
          root['journal']['habits'][0]['importedCounts']['2024-02-29'] = -1,
      (root) => root['journal']['archived'] = root['journal']['habits'],
      (root) => root['journal']['featured'] = 'unknown',
      (root) => root['journal']['checklist'][0]['id'] = 'unknown',
      (root) => root['journal']['checklist'][0]['included'] = 'yes',
    ]) {
      final root = jsonDecode(backup) as Map<String, dynamic>;
      change(root);
      expect(() => decodeBackup(jsonEncode(root)), throwsFormatException);
    }
  });

  testWidgets(
    'Settings exports, rejects malformed files and confirms restore',
    (tester) async {
      final picker = _Picker();
      final previousPicker = FilePickerPlatform.instance;
      FilePickerPlatform.instance = picker;
      addTearDown(() => FilePickerPlatform.instance = previousPicker);
      final messenger = tester.binding.defaultBinaryMessenger;
      String? saved;
      var failWrite = false;
      messenger.setMockMethodCallHandler(Journal.bridge, (call) async {
        if (call.method == 'write') {
          if (failWrite) throw PlatformException(code: 'write_failed');
          saved = call.arguments as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(Journal.bridge, null),
      );

      final journal = Journal([habit('one', 'Read')]);
      final prior = journal.encode();
      final replacement = Journal([habit('two', 'Walk')])..weeks = 20;
      await tester.pumpWidget(Cadence(journal));
      await tester.pumpAndSettle();

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.byTooltip('Settings'));
      await tap(find.text('Back up and restore'));
      await tap(find.text('Export backup'));
      expect(picker.exportedName, matches(r'^cadence-backup-.*\.json$'));
      expect(decodeBackup(utf8.decode(picker.exported!)).encode(), prior);

      picker.selected = _MemoryFile('{bad json');
      await tap(find.text('Import backup'));
      expect(
        find.text('Choose a valid Cadence backup JSON file.'),
        findsOneWidget,
      );
      expect(find.text('Replace your journal?'), findsNothing);
      expect(saved, isNull);
      expect(journal.encode(), prior);

      picker.selected = _MemoryFile(encodeBackup(replacement));
      await tap(find.text('Import backup'));
      expect(find.text('Replace your journal?'), findsOneWidget);
      expect(journal.encode(), prior);
      await tap(find.text('Cancel'));
      expect(saved, isNull);
      expect(journal.encode(), prior);

      failWrite = true;
      await tap(find.text('Import backup'));
      await tap(find.text('Replace journal'));
      expect(
        find.textContaining('Could not restore the backup'),
        findsOneWidget,
      );
      expect(journal.encode(), prior);

      failWrite = false;
      await tap(find.text('Import backup'));
      await tap(find.text('Replace journal'));
      expect(find.text('Backup restored.'), findsOneWidget);
      expect(journal.encode(), replacement.encode());
      expect(saved, replacement.encode());
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

class _Picker extends FilePickerPlatform {
  PlatformFile? selected;
  Uint8List? exported;
  String? exportedName;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => selected;

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileSaving,
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    exported = bytes;
    exportedName = fileName;
    return Uri.file(fileName);
  }
}

final class _MemoryFile extends PlatformFile {
  final Uint8List bytes;
  _MemoryFile(String text) : bytes = utf8.encode(text);

  @override
  String get name => 'backup.json';

  @override
  Uri get uri => Uri.file(name);

  @override
  Never get xFile => throw UnsupportedError('In-memory test file');

  @override
  int lengthSync() => bytes.length;

  @override
  Future<int> length() async => bytes.length;

  @override
  Future<Uint8List> readAsBytes() async => bytes;

  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(bytes);
}
