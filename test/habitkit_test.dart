import 'dart:convert';

import 'package:cadence/habitkit.dart';
import 'package:cadence/import_sheet.dart';
import 'package:cadence/style.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> fixture() => {
  'formatVersion': 2,
  'habits': [
    for (final id in ['one', 'two', 'three'])
      {
        'id': id,
        'name': 'Test habit $id',
        'createdAt': '2024-03-01T01:00:00Z',
        'orderIndex': id == 'two' ? 0 : 1,
        'archived': id == 'three',
        'icon': 'book',
        'color': 'sky',
      },
  ],
  'completions': [
    {
      'habitId': 'one',
      'date': '2024-03-01T00:00:00Z',
      'timezoneOffsetInMinutes': -60,
      'amountOfCompletions': 2,
    },
    {
      'habitId': 'two',
      'date': '2024-04-01T23:00:00Z',
      'timezoneOffsetInMinutes': 60,
      'amountOfCompletions': 1,
    },
    {
      'habitId': 'two',
      'date': '2024-04-02T23:00:00Z',
      'timezoneOffsetInMinutes': 60,
      'amountOfCompletions': 0,
    },
    {'habitId': 'three', 'date': '2024-04-02', 'amountOfCompletions': 4},
  ],
  'intervals': [
    {
      'habitId': 'one',
      'type': 'day',
      'endDate': '2024-03-15',
      'requiredNumberOfCompletionsPerDay': 2,
    },
    {
      'habitId': 'one',
      'type': 'week',
      'endDate': null,
      'requiredNumberOfCompletions': 3,
    },
  ],
};

final class MemoryFile extends PlatformFile {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
  final data = utf8.encode(jsonEncode(fixture()));
  @override
  Future<int> length() async => data.length;
  @override
  Future<Uint8List> readAsBytes() async => data;
}

class MemoryPicker extends FilePickerPlatform {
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
  }) async => MemoryFile();
}

void main() {
  test(
    'V2 uses the original local days, count, order, active goal and archive',
    () {
      final data = HabitKitImport.parse(jsonEncode(fixture()));
      expect(data.active.first.name, 'Test habit two');
      expect(data.active.first.log, {'2024-04-02'});
      expect(data.active.last.log, {'2024-02-29'});
      expect(data.active.last.weeklyGoal, 3);
      expect(data.active.last.count(DateTime.utc(2024, 2, 29)), 2);
      expect(data.active.first.importedCounts['2024-04-03'], 0);
      expect(data.archived.single.count(DateTime.utc(2024, 4, 2)), 4);
      expect(data.days, 3);
      expect(data.records, 4);
    },
  );
  test('Merges survive reload without overwriting local edits or duplicating imported days', () {
    final store = Journal(examples(today()));
    store.habits.first.sample = false;
    final data = HabitKitImport.parse(jsonEncode(fixture()));
    data.merge(store, removeExamples: true);
    expect(store.habits, hasLength(3));
    store.habits.last
      ..name = 'Changed'
      ..toggle(DateTime.utc(2024, 2, 29));
    final saved = store.encode();
    final restored = Journal([])..restore(saved);
    data.merge(restored, removeExamples: true);
    expect(restored.encode(), saved);
    final updated = fixture();
    updated['completions'].add({
      'habitId': 'one',
      'date': '2024-04-20',
      'amountOfCompletions': 1,
    });
    HabitKitImport.parse(jsonEncode(updated))
        .merge(restored, removeExamples: true);
    expect(restored.habits.last.name, 'Changed');
    expect(restored.habits.last.log, {'2024-04-20'});
  });
  test('Rejects a wrong version, orphaned check-ins and invalid dates before merge', () {
    for (final value in [
      fixture()..['formatVersion'] = 1,
      fixture()..['habits'].removeLast(),
      fixture()..['completions'][0]['date'] = '2025-02-29',
    ]) {
      expect(
        () => HabitKitImport.parse(jsonEncode(value)),
        throwsFormatException,
      );
    }
  });
  testWidgets(
    'file selection previews before saving and archived habits can be restored',
    (tester) async {
      final picker = FilePickerPlatform.instance;
      addTearDown(() => FilePickerPlatform.instance = picker);
      FilePickerPlatform.instance = MemoryPicker();
      String? saved;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        Journal.bridge,
        (call) async {
          if (call.method == 'write') saved = call.arguments as String;
          return null;
        },
      );
      await tester.runAsync(() async {
        await (FontLoader(
          'Inter',
        )..addFont(rootBundle.load('assets/Inter.ttf'))).load();
        await Future<void>.delayed(Duration.zero);
      });
      final store = Journal(examples(today()));
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 740);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (c) => Column(
                children: [
                  TextButton(
                    onPressed: () => modal(c, ImportSheet(store)),
                    child: const Text('Open'),
                  ),
                  TextButton(
                    onPressed: () => modal(c, ArchiveSheet(store)),
                    child: const Text('Archive'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Open'));
      await tap(find.text('Choose JSON file'));
      expect(find.text('Test habit two'), findsOneWidget);
      expect(saved, isNull);
      await tap(find.text('Import habits'));
      expect(store.habits.length, 2);
      expect((Journal([])..restore(saved!)).archived, hasLength(1));
      await tap(find.text('Archive'));
      await tap(find.byTooltip('Restore Test habit three'));
      expect(store.archived, isEmpty);
      expect(store.habits.last.log, {'2024-04-02'});
    },
  );
}
