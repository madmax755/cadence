import 'dart:convert';

import 'package:cadence/main.dart';
import 'package:cadence/style.dart';
import 'package:cadence/coach.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final monday = DateTime.utc(2024, 2, 26);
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
      ..weeks = 30;
    final b = Journal([])..restore(a.encode());
    expect(b.list, true);
    expect(b.weeks, 30);
    expect(b.focus?.name, 'Workout');
    expect(b.habits.first.streak(monday), 12);
    expect(b.habits[2].log, a.habits[2].log);
    expect(b.encode(), a.encode());
    expect(localReport(b, monday, prompts[2]), contains('Drink water'));
  });
  test(
    'AI is opt-in, sends only 28 days of status, and handles errors',
    () async {
      var requests = 0;
      final s = CoachSession(
        client: MockClient((request) async {
          requests++;
          if (requests == 2) return http.Response('denied', 401);
          expect(request.headers['Authorization'], 'Bearer test-only');
          final payload = jsonDecode(request.body);
          final data = jsonDecode(payload['messages'][1]['content']);
          expect(data['history'][0]['last28DaysOldestFirst'], hasLength(28));
          expect(data['history'][0].containsKey('log'), isFalse);
          expect(data['question'], 'What next?');
          return http.Response(
            '{"choices":[{"message":{"content":"Try a walk."}}]}',
            200,
          );
        }),
      );
      final journal = Journal(examples(today()));
      await s.ask(prompts.first, journal);
      expect(requests, 0);
      s.configure(
        'https://example.invalid/v1/chat/completions',
        'example',
        'test-only',
      );
      await s.ask('What next?', journal);
      expect(s.answer, 'Try a walk.');
      expect(journal.encode(), isNot(contains('test-only')));
      await s.ask('Again', journal);
      expect(s.error, contains('401'));
      s.clear();
      expect(s.token, isEmpty);
      s.dispose();
    },
  );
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
      await tap(find.text('AI Coach'));
      await tap(find.text('Review my week'));
      expect(find.textContaining('seven days'), findsOneWidget);
      await tap(find.text('Connect AI'));
      await tap(find.byTooltip('Close'));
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
