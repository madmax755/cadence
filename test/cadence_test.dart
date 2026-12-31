import 'dart:convert';

import 'package:cadence/main.dart';
import 'package:cadence/reviews.dart';
import 'package:cadence/style.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final monday = DateTime.utc(2024, 2, 26);
  test('Habit dates roll over at the configured local minute', () {
    final newYear = DateTime.utc(2027);
    expect(habitDay(DateTime(2027, 1, 1, 3, 59, 59)), shift(newYear, -1));
    expect(habitDay(DateTime(2027, 1, 1, 4)), newYear);
    expect(habitDay(DateTime(2027), startMinutes: 0), newYear);
    expect(
      habitDay(DateTime(2027, 1, 1, 6, 29), startMinutes: 390),
      shift(newYear, -1),
    );
    expect(habitDay(DateTime(2027, 1, 1, 6, 30), startMinutes: 390), newYear);
  });

  test(
    'Activity on leap week skips rest days and breaks on missed scheduled days',
    () {
      final h = Habit(
        id: '1',
        name: 'Piano',
        icon: 1,
        color: 1,
        days: {1, 3, 5},
        start: monday,
      );
      h.toggle(monday);
      h.toggle(shift(monday, 2));
      expect(h.streak(shift(monday, 4)), 2);
      expect(h.streak(shift(monday, 5)), 0);
      expect(h.best(shift(monday, 5)), 2);
      h.toggle(shift(monday, 4));
      expect(h.stats(shift(monday, 6), 7), (hits: 3, due: 3));
      expect(h.streak(shift(monday, 7)), 3);
      h.toggle(monday);
      expect(h.streak(shift(monday, 7)), 2);
      expect(keyOf(shift(monday, 3)), '2024-02-29');
    },
  );
  test('Journal preserves the featured habit, settings and history across restarts', () {
    final a = Journal(examples(monday))
      ..list = true
      ..featured = 'example3'
      ..weeks = 30
      ..dayStartMinutes = 390;
    final b = Journal([])..restore(a.encode());
    expect(b.list, true);
    expect(b.weeks, 30);
    expect(b.dayStartMinutes, 390);
    expect(b.focus?.name, 'Workout');
    expect(b.habits.first.streak(monday), 12);
    expect(b.habits[2].log, a.habits[2].log);
    expect(b.encode(), a.encode());
    expect(localReport(b, monday, prompts[2]), contains('Drink water'));
  });

  testWidgets('Late-night check-ins follow the day start chosen in Settings', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(480, 900);
    final messenger = tester.binding.defaultBinaryMessenger;
    String? saved;
    messenger.setMockMethodCallHandler(Journal.bridge, (call) async {
      if (call.method == 'write') saved = call.arguments as String;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(Journal.bridge, null));
    var localNow = DateTime(2024, 2, 27, 2, 30);
    final habit = Habit(
      id: 'read',
      name: 'Read',
      icon: 1,
      color: 1,
      days: {DateTime.monday, DateTime.tuesday},
      start: monday,
    );
    final store = Journal([habit], localNow: () => localNow);
    await tester.pumpWidget(Cadence(store));
    await tester.pumpAndSettle();

    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.byTooltip('Check in Read'));
    expect(habit.log, {'2024-02-26'});
    store.check(habit, shift(monday, 1));
    expect(habit.log, {'2024-02-26'});

    localNow = DateTime(2024, 2, 27, 4);
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Check in Read'), findsOneWidget);
    localNow = DateTime(2024, 2, 27, 2, 30);
    store.refreshDay();
    await tester.pumpAndSettle();
    expect(find.byTooltip('Undo Read'), findsOneWidget);

    await tap(find.byTooltip('Settings'));
    expect(find.text('4:00 AM'), findsOneWidget);
    await tap(find.text('Day starts at'));
    await tap(find.byTooltip('Switch to text input mode'));
    final fields = find.descendant(
      of: find.byType(TimePickerDialog),
      matching: find.byType(TextFormField),
    );
    await tester.enterText(fields.at(0), '2');
    await tester.enterText(fields.at(1), '15');
    await tap(find.text('OK'));
    expect(find.text('2:15 AM'), findsOneWidget);
    await tap(find.byTooltip('Close'));
    await tap(find.byTooltip('Check in Read'));
    expect(habit.log, {'2024-02-26', '2024-02-27'});
    expect(jsonDecode(saved!)['dayStartMinutes'], 135);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  test('Reviews use local check-ins and exclude archived habits', () {
    final active = Habit(
      id: 'walk',
      name: 'Walk',
      icon: 0,
      color: 0,
      days: allDays,
      start: shift(monday, -6),
    )..toggle(monday);
    final journal = Journal([active])..archived = examples(monday);

    expect(localReport(journal, monday, prompts.first), contains('1 of 7'));
    expect(localReport(journal, monday, prompts.last), contains('Walk'));
    expect(localReport(journal, monday, prompts[1]), contains('Nothing left'));
  });
  testWidgets('Widget updates on resume keep the active habit instance', (
    tester,
  ) async {
    final store = Journal(examples(today()));
    final habit = store.habits.first;
    final widgetCopy = Journal([])..restore(store.encode());
    widgetCopy.habits.first.toggle(today());
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      Journal.bridge,
      (call) async => widgetCopy.encode(),
    );
    await store.load();
    expect(store.habits.first, same(habit));
    expect(habit.done(today()), false);
  });
  testWidgets(
    'Check in, undo, edit history, create a habit and navigate on mobile',
    (tester) async {
      await tester.runAsync(() async {
        await (FontLoader(
          'Inter',
        )..addFont(rootBundle.load('assets/Inter.ttf'))).load();
        await Future<void>.delayed(Duration.zero);
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 812);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        Journal.bridge,
        (call) async => null,
      );
      final store = Journal(examples(today()));
      await tester.pumpWidget(Cadence(store));
      await tester.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f.first);
        await tester.tap(f.first);
        await tester.pumpAndSettle();
      }

      expect(find.text('3 of 6 habits completed'), findsOneWidget);
      await tap(find.byTooltip('Check in Read'));
      expect(find.text('4 of 6 habits completed'), findsOneWidget);
      await tap(find.byTooltip('Undo Read'));
      await tap(find.text('Morning run'));
      await tap(find.text('Undo today'));
      expect(store.habits.first.done(today()), false);
      await tap(find.byTooltip('Close'));
      await tap(find.text('New'));
      await tester.enterText(find.byType(TextField), 'Stretch');
      await tap(find.text('Create habit'));
      expect(store.habits.first.name, 'Stretch');
      await tap(find.byTooltip('List view'));
      expect(store.list, true);
      await tap(find.text('Insights'));
      await tap(find.text('30d'));
      await tap(find.text('Widgets'));
      await tap(find.byTooltip('Check in Stretch'));
      expect(store.habits.first.done(today()), true);
      await tap(find.text('Reorder habits'));
      await tap(find.byTooltip('Move Morning run up'));
      await tap(find.text('Done'));
      expect(store.habits.first.name, 'Morning run');
      await tap(find.text('Reviews'));
      await tap(find.text('Review my week'));
      expect(find.textContaining('seven days'), findsOneWidget);
      await tap(find.text('Habits'));
      await tap(find.byTooltip('Settings'));
      await tap(find.text('Remove example habits'));
      await tap(find.text('Remove examples'));
      expect(store.habits.single.name, 'Stretch');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
