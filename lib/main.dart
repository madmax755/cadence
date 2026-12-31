import 'dart:async';

import 'package:flutter/services.dart';

import 'style.dart';
import 'dashboard.dart';
import 'editor.dart';
import 'extras.dart';
import 'local_notifications.dart';
import 'reminders.dart';
import 'reviews.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
  final journal = Journal(
    [],
    reminderScheduler: Journal.native ? LocalNotifications() : null,
  );
  try {
    await journal.load(first: true);
  } catch (_) {
    runApp(
      const MaterialApp(
        home: Scaffold(
          backgroundColor: bg,
          body: Center(
            child: Text(
              'Could not open your journal. Please restart Cadence.',
              style: TextStyle(color: light),
            ),
          ),
        ),
      ),
    );
    return;
  }
  runApp(Cadence(journal));
}

class Cadence extends StatelessWidget {
  final Journal store;
  const Cadence(this.store, {super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Cadence',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      brightness: Brightness.dark,
      fontFamily: 'Inter',
      scaffoldBackgroundColor: bg,
      colorScheme: ColorScheme.fromSeed(
        seedColor: accent,
        brightness: Brightness.dark,
        surface: panel,
        primary: accent,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: bg,
        hintStyle: type(15, color: faint),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: accent),
        ),
      ),
      iconTheme: const IconThemeData(color: light),
      dividerColor: border,
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 400),
        decoration: box(r: 8, color: inset),
        textStyle: type(12),
      ),
    ),
    home: Home(store),
  );
}

class Home extends StatefulWidget {
  final Journal store;
  const Home(this.store, {super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  String? reviewTopic;
  final scroll = ScrollController();
  int tab = 0;
  Timer? clock;
  int reset = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    tick();
  }

  void tick() {
    clock?.cancel();
    widget.store.refreshDay();
    final now = DateTime.now();
    clock = Timer(
      Duration(milliseconds: 60000 - now.second * 1000 - now.millisecond),
      tick,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      tick();
      if (Journal.native) widget.store.load();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    clock?.cancel();
    scroll.dispose();
    super.dispose();
  }

  void navigate(int i) {
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() {
      if (tab == 0 && i == 0) reset++;
      tab = i;
    });
  }

  static const nav = [
    (LucideIcons.layoutGrid, 'Habits'),
    (LucideIcons.chartColumn, 'Insights'),
    (LucideIcons.panelsTopLeft, 'Widgets'),
    (LucideIcons.clipboardList, 'Reviews'),
  ];
  Widget navigation(bool mobile) {
    return Row(
      mainAxisSize: mobile ? MainAxisSize.max : MainAxisSize.min,
      children: [
        for (int i = 0; i < nav.length; i++)
          if (mobile)
            Expanded(child: navItem(i, true))
          else
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: navItem(i, false),
            ),
      ],
    );
  }

  Widget navItem(int i, bool mobile) {
    final active = tab == i;
    final color = active ? accent : muted;
    return Tap(
      onTap: () => navigate(i),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: mobile ? 0 : 16,
          vertical: mobile ? 10 : 11,
        ),
        decoration: active && !mobile
            ? box(r: 11, color: const Color(0xff282236), line: null)
            : null,
        child: Flex(
          direction: mobile ? Axis.vertical : Axis.horizontal,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(nav[i].$1, size: mobile ? 21 : 17, color: color),
            gap(mobile ? 4 : 9),
            Text(
              nav[i].$2,
              style: type(
                mobile ? 11 : 14,
                weight: active ? semi : FontWeight.w500,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final mobile = w < 940;
    final margin = w < 600
        ? 16.0
        : w < 1100
        ? 28.0
        : 48.0;
    final store = widget.store;
    Widget center(Widget child) => Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: margin),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1152),
          child: child,
        ),
      ),
    );
    return Scaffold(
      bottomNavigationBar: mobile
          ? DecoratedBox(
              decoration: const BoxDecoration(
                color: panel,
                border: Border(top: BorderSide(color: border)),
              ),
              child: SafeArea(top: false, child: navigation(true)),
            )
          : null,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Container(
              height: mobile ? 68 : 80,
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: Color(0xff25252c))),
              ),
              child: center(
                SizedBox.expand(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Tap(
                        onTap: () => navigate(0),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Brand(),
                            gap(10),
                            Text(
                              'Cadence',
                              style: type(
                                mobile ? 21 : 24,
                                weight: bold,
                                space: -.95,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (!mobile) navigation(false),
                      Row(
                        children: [
                          actionIcon(
                            LucideIcons.settings,
                            'Settings',
                            () => modal(context, Settings(store)),
                            size: 21,
                            side: 38,
                          ),
                          gap(mobile ? 6 : 15),
                          button(
                            w < 380 ? 'New' : 'New habit',
                            () async {
                              if (await modal<bool>(context, Editor(store)) ==
                                      true &&
                                  mounted) {
                                navigate(0);
                              }
                            },
                            icon: LucideIcons.plus,
                            height: mobile ? 38 : 42,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: ListenableBuilder(
                listenable: store,
                builder: (context, child) {
                  final now = store.today;
                  return SingleChildScrollView(
                    controller: scroll,
                    padding: EdgeInsets.only(top: mobile ? 18 : 28, bottom: 44),
                    child: center(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (store.saveError)
                            TextButton(
                              onPressed: store.save,
                              child: const Text(
                                'Changes could not be saved. Tap to retry.',
                              ),
                            ),
                          switch (store.reminderStatus) {
                            ReminderStatus.ready => const SizedBox.shrink(),
                            ReminderStatus.permissionRequired => const Padding(
                              padding: EdgeInsets.all(8),
                              child: Text(
                                'Allow Cadence notifications in device settings to receive reminders.',
                              ),
                            ),
                            ReminderStatus.limitReached => const Padding(
                              padding: EdgeInsets.all(8),
                              child: Text(
                                'The device limit was reached. Turn off some reminders to make room for the rest.',
                              ),
                            ),
                            ReminderStatus.failed => TextButton(
                              onPressed: store.refreshReminders,
                              child: const Text(
                                'Reminders could not be scheduled. Tap to retry.',
                              ),
                            ),
                          },
                          switch (tab) {
                            1 => Insights(store, now),
                            2 => WidgetStudio(store, now),
                            3 => Reviews(
                              store,
                              now,
                              reviewTopic,
                              (topic) => setState(() => reviewTopic = topic),
                            ),
                            _ => Dashboard(store, now, key: ValueKey(reset)),
                          },
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class Brand extends StatelessWidget {
  const Brand({super.key});
  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 32,
    child: Stack(
      children: [
        for (int i = 0; i < 9; i++)
          Positioned(
            left: 11.5 * (i % 3),
            top: 11.5 * (i ~/ 3),
            child: Container(
              width: 9,
              height: 9,
              decoration: box(
                r: 2.4,
                line: null,
                color: Color(
                  const [
                    0xff4a3d67,
                    0xff8965da,
                    0xffc7aaff,
                    0xff8965da,
                    0xffc7aaff,
                    0xffb391ff,
                    0xffc7aaff,
                    0xffb391ff,
                    0xff8965da,
                  ][i],
                ),
              ),
            ),
          ),
      ],
    ),
  );
}
