import 'dart:convert';

import 'package:cadence/checklist.dart';
import 'package:cadence/main.dart';
import 'package:cadence/style.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('old journals include every active habit even on a rest day', () {
    final date = DateTime.utc(2026, 12, 29);
    final old = Journal(examples(date));
    old.habits.first.days = {7};
    old.habits.first.log.clear();
    old.archived.add(old.habits.removeLast());
    final json = jsonDecode(old.encode()) as Map<String, dynamic>
      ..remove('checklist');
    final updated = Journal([])..restore(jsonEncode(json));
    expect(updated.checklist.length, 5);
    expect(updated.checklist.first.scheduled(date), isFalse);
    expect(updated.checklist.map((h) => h.id), old.habits.map((h) => h.id));
  });

  testWidgets(
    'selection is stable through rename, dashboard reorder, deletions, new habits and reload',
    (tester) async {
      final journal = Journal(examples(today()));
      final items = journal.habits;
      String? saved;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        Journal.bridge,
        (call) async {
          if (call.method == 'write') saved = call.arguments as String;
          return null;
        },
      );
      await journal.configureChecklist(items.reversed.toList(), {
        items.first.id,
      });
      items.last.name = 'Evening pages';
      items.removeAt(2);
      items.insert(
        0,
        Habit(
          id: 'new',
          name: 'New habit',
          icon: 2,
          color: 2,
          days: allDays,
          start: today(),
        ),
      );
      items.insert(2, items.removeLast());
      await journal.save();
      final restored = Journal([])..restore(saved!);
      expect(restored.checklist.map((h) => h.id), [
        'example5',
        'example4',
        'example3',
        'example1',
        'new',
      ]);
      expect(restored.checklist.first.name, 'Evening pages');
      expect(restored.checklistOrder.length, 6);
      expect(restored.habits.first.id, 'new');
      await restored.configureChecklist(
        restored.checklistOrder,
        restored.habits.map((h) => h.id).toSet(),
      );
      expect((Journal([])..restore(saved!)).checklist, isEmpty);
    },
  );

  testWidgets(
    'checklist preview, drag order, cancel, save and pin on a narrow screen',
    (tester) async {
      await tester.runAsync(() async {
        await (FontLoader(
          'Inter',
        )..addFont(rootBundle.load('assets/Inter.ttf'))).load();
        await Future<void>.delayed(Duration.zero);
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      final journal = Journal(examples(today()));
      final pinned = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        Journal.bridge,
        (call) async {
          if (call.method == 'pin') {
            pinned.add(call.arguments as String);
            return true;
          }
          return null;
        },
      );
      await tester.pumpWidget(Cadence(journal));
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f.first);
        await tester.tap(f.first);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Widgets'));
      final read = find.byKey(const ValueKey('checklist-example1'));
      await tap(read);
      expect(journal.habits[1].done(today()), isTrue);
      await tap(read);
      expect(journal.habits[1].done(today()), isFalse);
      await tap(find.text('Choose habits & order'));
      await tap(find.text('Clear all'));
      await tap(find.byTooltip('Cancel'));
      expect(journal.checklist, hasLength(6));
      await tap(find.text('Choose habits & order'));
      await tap(find.byKey(const ValueKey('include-example3')));
      final handle = find.byKey(const ValueKey('handle-example0'));
      final drag = await tester.startGesture(tester.getCenter(handle));
      await tester.pumpAndSettle();
      final distance =
          tester.getCenter(find.byKey(const ValueKey('handle-example2'))).dy -
          tester.getCenter(handle).dy;
      for (var step = 0; step < 10; step++) {
        await drag.moveBy(Offset(0, distance / 10));
        await tester.pump(const Duration(milliseconds: 60));
      }
      await tester.pumpAndSettle();
      await drag.up();
      await tester.pumpAndSettle();
      await tap(find.text('Save checklist'));
      expect(journal.checklist.map((h) => h.id), [
        'example1',
        'example2',
        'example0',
        'example4',
        'example5',
      ]);
      expect(journal.habits.first.id, 'example0');
      expect(find.byKey(const ValueKey('checklist-example3')), findsNothing);
      await tap(
        find.descendant(
          of: find.byType(ChecklistCard),
          matching: find.text('Add to home screen'),
        ),
      );
      expect(pinned, ['checklist']);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
