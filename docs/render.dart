import 'package:cadence/main.dart';
import 'package:cadence/style.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('layout', (tester) async {
    for (final entry in {
      'Inter': 'assets/Inter.ttf',
      'packages/lucide_icons_flutter/Lucide':
          'packages/lucide_icons_flutter/assets/lucide.ttf',
      'packages/lucide_icons_flutter/Lucide600': 'packages/lucide_icons_flutter/assets/build_font/LucideVariable-w600.ttf',
    }.entries) {
      await (FontLoader(
        entry.key,
      )..addFont(rootBundle.load(entry.value))).load();
    }
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 1000);
    await tester.pumpWidget(Cadence(Journal(examples(today()))));
    await tester.runAsync(() async {
      await precacheImage(
        const AssetImage('assets/dusk.png'),
        tester.element(find.byType(Home)),
      );
    });
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('desktop.png'),
    );
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('phone.png'));
    for (final width in [320, 360, 420, 560, 640, 768, 940, 1050, 1190, 1366]) {
      tester.view.physicalSize = Size(width.toDouble(), 850);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    tester.view.physicalSize = const Size(390, 920);
    for (final tab in ['Widgets', 'Insights', 'AI Coach']) {
      await tester.pumpAndSettle();
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('${tab.split(" ").first.toLowerCase()}.png'),
      );
      if (tab == 'Widgets') {
        await tester.tap(find.text('Choose habits & order'));
        await tester.pumpAndSettle();
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('checklist-settings.png'),
        );
        await tester.tap(find.byTooltip('Cancel'));
        await tester.pumpAndSettle();
      }
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
