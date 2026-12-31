import 'backup_sheet.dart';
import 'checklist.dart';
import 'import_sheet.dart';
import 'style.dart';
import 'dashboard.dart';
import 'editor.dart';

class Settings extends StatelessWidget {
  final Journal store;
  const Settings(this.store, {super.key});

  Widget dayStartSetting(BuildContext context) {
    final time = TimeOfDay(
      hour: store.dayStartMinutes ~/ 60,
      minute: store.dayStartMinutes % 60,
    );
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text('Day starts at', style: type(16, weight: semi)),
      subtitle: Text(
        'Check-ins before this time count toward the previous day.',
        style: type(14, color: muted, height: 1.5),
      ),
      trailing: Text(time.format(context), style: type(15, color: accent)),
      onTap: () async {
        final selected = await pickTime(context, time);
        if (selected == null) return;
        store.dayStartMinutes = selected.hour * 60 + selected.minute;
        await store.save();
      },
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) => Sheet(
      'Settings',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          dayStartSetting(context),
          gap(16),
          const Divider(),
          gap(16),
          Text('History grid', style: type(16, weight: semi)),
          gap(6),
          Text(
            'Each column is a week, Monday to Sunday. Brighter squares mark consecutive check-ins.',
            style: type(14, color: muted, height: 1.5),
          ),
          gap(14),
          Row(
            children: [
              for (final n in [20, 24, 30])
                Expanded(
                  child: Tap(
                    onTap: () {
                      store.weeks = n;
                      store.save();
                    },
                    child: Container(
                      margin: const EdgeInsets.all(3),
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      decoration: box(
                        r: 10,
                        color: store.weeks == n ? accent : inset,
                      ),
                      child: Text(
                        '$n weeks',
                        textAlign: TextAlign.center,
                        style: type(
                          13,
                          color: store.weeks == n ? dark : light,
                          weight: semi,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (Journal.native)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('Check-in haptics', style: type(15)),
              value: store.haptics,
              onChanged: (v) {
                store.haptics = v;
                store.save();
              },
            ),
          gap(18),
          const Divider(),
          gap(16),
          Text('Local storage', style: type(16, weight: semi)),
          gap(7),
          Text(
            'Back up your habits, check-ins and settings to a JSON file.',
            style: type(14, color: muted, height: 1.5),
          ),
          gap(16),
          button(
            'Back up and restore',
            () => modal(context, BackupSheet(store)),
            icon: LucideIcons.download,
          ),
          gap(10),
          button(
            'Import from HabitKit',
            () async {
              if (await modal<bool>(context, ImportSheet(store)) == true &&
                  context.mounted) {
                toast(context, 'HabitKit history imported.');
                Navigator.pop(context);
              }
            },
            primary: false,
            icon: LucideIcons.fileUp,
          ),
          if (store.archived.isNotEmpty) ...[
            gap(10),
            button(
              'Archived habits (${store.archived.length})',
              () => modal(context, ArchiveSheet(store)),
              primary: false,
              icon: LucideIcons.archive,
            ),
          ],
          if (store.habits.any((h) => h.sample)) ...[
            gap(18),
            Text(
              'You started with six example habits. Removing them keeps habits you created or renamed.',
              style: type(14, color: muted, height: 1.5),
            ),
            gap(16),
            button(
              'Remove example habits',
              () async {
                if (await confirm(
                      context,
                      'Remove examples?',
                      'This removes the remaining sample habits and their check-ins, including any you added to them.',
                      'Remove examples',
                    ) &&
                    context.mounted) {
                  store.habits.removeWhere((h) => h.sample);
                  store.save();
                  Navigator.pop(context);
                }
              },
              primary: false,
              icon: LucideIcons.trash2,
            ),
          ],
        ],
      ),
    ),
  );
}

class Insights extends StatefulWidget {
  final Journal store;
  final DateTime now;
  const Insights(this.store, this.now, {super.key});
  @override
  State<Insights> createState() => _InsightsState();
}

class _InsightsState extends State<Insights> {
  int period = 7;
  @override
  Widget build(BuildContext context) {
    final habits = widget.store.habits;
    final date = widget.now;
    final byDay = List.generate(period, (i) {
      final d = shift(date, i - period + 1);
      return (
        date: d,
        count: habits.where((h) => h.done(d)).length,
        total: habits.where((h) => h.scheduled(d)).length,
      );
    });
    final count = byDay.fold(0, (v, e) => v + e.count),
        due = byDay.fold(0, (v, e) => v + e.total);
    final small = MediaQuery.sizeOf(context).width < 650;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Insights',
                style: type(small ? 24 : 32, weight: bold),
              ),
            ),
            for (final n in [7, 30, 90])
              Tap(
                onTap: () => setState(() => period = n),
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: small ? 12 : 19,
                    vertical: 10,
                  ),
                  decoration: box(
                    r: 10,
                    line: null,
                    color: n == period ? inset : bg,
                  ),
                  child: Text(
                    small ? '${n}d' : '$n days',
                    style: type(14, color: n == period ? accent : muted),
                  ),
                ),
              ),
          ],
        ),
        gap(22),
        Container(
          padding: EdgeInsets.all(small ? 18 : 28),
          decoration: box(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${due == 0 ? 0 : (100 * count / due).round()}% complete',
                style: type(26, weight: bold),
              ),
              gap(4),
              Text(
                '$count of $due scheduled check-ins',
                style: type(14, color: muted),
              ),
              gap(26),
              SizedBox(
                height: 150,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final day in byDay)
                      Expanded(
                        child: Tooltip(
                          message:
                              '${DateFormat.MMMd().format(day.date)}  ·  ${day.count}/${day.total}',
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: period == 7
                                  ? 6
                                  : period == 30
                                  ? 1.5
                                  : 0.5,
                            ),
                            child: Container(
                              decoration: box(r: 6, color: inset, line: null),
                              alignment: Alignment.bottomCenter,
                              child: FractionallySizedBox(
                                heightFactor: day.total == 0
                                    ? 0
                                    : day.count / day.total,
                                child: Container(
                                  decoration: box(
                                    r: 6,
                                    line: null,
                                    color: accent,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              gap(10),
              if (period == 7)
                Row(
                  children: [
                    for (final day in byDay)
                      Expanded(
                        child: Text(
                          DateFormat('EEE').format(day.date),
                          textAlign: TextAlign.center,
                          style: type(12, color: faint),
                        ),
                      ),
                  ],
                )
              else
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (final i in [0, period ~/ 2, period - 1])
                      Text(
                        DateFormat.MMMd().format(byDay[i].date),
                        style: type(12, color: faint),
                      ),
                  ],
                ),
            ],
          ),
        ),
        gap(26),
        Text('By habit', style: type(21, weight: semi)),
        gap(14),
        if (habits.isEmpty)
          Text(
            'Create a habit to see your progress here.',
            style: type(15, color: muted),
          ),
        for (final h in habits)
          Builder(
            builder: (ctx) {
              final stats = h.stats(date, period);
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Container(
                  decoration: box(),
                  child: Tap(
                    onTap: () => modal(ctx, Details(h, widget.store, date)),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          habitBadge(h, size: 40),
                          gap(12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        h.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: type(15, weight: semi),
                                      ),
                                    ),
                                    Text(
                                      '${stats.hits} of ${stats.due}',
                                      style: type(13, color: muted),
                                    ),
                                  ],
                                ),
                                gap(9),
                                LinearProgressIndicator(
                                  value: stats.due == 0
                                      ? 0
                                      : stats.hits / stats.due,
                                  borderRadius: BorderRadius.circular(8),
                                  backgroundColor: border,
                                  color: h.tint,
                                ),
                              ],
                            ),
                          ),
                          gap(14),
                          const Icon(
                            LucideIcons.chevronRight,
                            color: faint,
                            size: 18,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

class WidgetStudio extends StatelessWidget {
  final Journal store;
  final DateTime now;
  const WidgetStudio(this.store, this.now, {super.key});
  Future<void> pin(BuildContext context, String kind) async {
    final ok = await Journal.bridge.invokeMethod<bool>('pin', kind);
    if (ok != true && context.mounted) {
      toast(
        context,
        'Long-press your home screen and choose Widgets → Cadence.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final h = store.focus;
    final due = store.habits.where((v) => v.scheduled(now)).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Home screen widgets', style: type(29, weight: bold)),
        gap(8),
        Text(
          Journal.android
              ? 'Pin a widget below or find Cadence in your launcher’s widget picker.'
              : Journal.ios
              ? 'Touch and hold your Home Screen, choose Edit → Add Widget and search for Cadence.'
              : 'Try the interactive previews here. Install the Android or iOS app to add home screen widgets.',
          style: type(15, color: muted, height: 1.5),
        ),
        gap(22),
        ChecklistCard(store, now, onPin: () => pin(context, 'checklist')),
        gap(18),
        LayoutBuilder(
          builder: (c, b) {
            final width = b.maxWidth < 760 ? b.maxWidth : (b.maxWidth - 20) / 2;
            return Wrap(
              spacing: 18,
              runSpacing: 18,
              children: [
                for (final single in [false, true])
                  Container(
                    width: width,
                    decoration: box(),
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            height: 245,
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            decoration: const BoxDecoration(
                              image: DecorationImage(
                                image: AssetImage('assets/dusk.png'),
                                fit: BoxFit.cover,
                                alignment: Alignment(.6, 0),
                              ),
                            ),
                            child: Container(
                              width: 300,
                              padding: const EdgeInsets.all(16),
                              decoration: box(
                                color: const Color(0xf518171f),
                                r: 21,
                              ),
                              child: single
                                  ? h == null
                                        ? const Text('Create a habit first')
                                        : Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Row(
                                                children: [
                                                  Expanded(
                                                    child: Text(
                                                      h.name,
                                                      style: type(
                                                        16,
                                                        weight: semi,
                                                      ),
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                    ),
                                                  ),
                                                  CheckButton(
                                                    checked: h.done(now),
                                                    habit: h,
                                                    tap: () =>
                                                        store.check(h, now),
                                                  ),
                                                ],
                                              ),
                                              gap(12),
                                              Heatmap(
                                                h,
                                                now,
                                                weeks: 18,
                                                labels: false,
                                              ),
                                            ],
                                          )
                                  : Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Row(
                                          children: [
                                            Text(
                                              'Today',
                                              style: type(18, weight: bold),
                                            ),
                                            const Spacer(),
                                            Text(
                                              '${due.where((v) => v.done(now)).length} / ${due.length}',
                                              style: type(14, color: accent),
                                            ),
                                          ],
                                        ),
                                        if (due.isEmpty)
                                          const Text('No habits due'),
                                        for (final item in due.take(3))
                                          Tap(
                                            onTap: () => store.check(item, now),
                                            child: Padding(
                                              padding: const EdgeInsets.only(
                                                top: 13,
                                                bottom: 4,
                                              ),
                                              child: Row(
                                                children: [
                                                  Icon(
                                                    LucideIcons.circle,
                                                    size: 10,
                                                    color: item.tint,
                                                  ),
                                                  gap(10),
                                                  Expanded(
                                                    child: Text(
                                                      item.name,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: type(14),
                                                    ),
                                                  ),
                                                  Icon(
                                                    item.done(now)
                                                        ? LucideIcons
                                                              .circleCheck
                                                        : LucideIcons.circle,
                                                    color: item.tint,
                                                    size: 20,
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                            ),
                          ),
                        ),
                        gap(18),
                        Text(
                          single ? 'Habit grid' : 'Today',
                          style: type(19, weight: semi),
                        ),
                        gap(6),
                        Text(
                          single
                              ? 'Follow one habit’s history. Choose the habit for your grid widget below.'
                              : 'Check in on the first three habits scheduled today and see your daily total.',
                          style: type(14, height: 1.5, color: muted),
                        ),
                        if (!single && store.habits.length > 1) ...[
                          gap(16),
                          button(
                            'Reorder habits',
                            () => modal(context, HabitOrder(store)),
                            primary: false,
                            icon: LucideIcons.list,
                          ),
                        ],
                        if (single && h != null) ...[
                          gap(12),
                          DropdownButton<String>(
                            value: h.id,
                            isExpanded: true,
                            items: [
                              for (final v in store.habits)
                                DropdownMenuItem(
                                  value: v.id,
                                  child: Text(
                                    v.name,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: (id) {
                              store.featured = id;
                              store.save();
                            },
                          ),
                        ],
                        if (Journal.android) ...[
                          gap(16),
                          button(
                            'Add to home screen',
                            () => pin(context, single ? 'grid' : 'today'),
                            icon: LucideIcons.plus,
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class HabitOrder extends StatelessWidget {
  final Journal store;
  const HabitOrder(this.store, {super.key});
  void move(int i, int to) {
    store.habits.insert(to, store.habits.removeAt(i));
    store.save();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) => Sheet(
      'Reorder habits',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'This order applies to the dashboard and the Today widget. The widget shows the first three habits due each day.',
            style: type(14, height: 1.5, color: muted),
          ),
          gap(16),
          for (final (i, h) in store.habits.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  habitBadge(h, size: 34),
                  gap(10),
                  Expanded(
                    child: Text(
                      h.name,
                      style: type(14),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  actionIcon(
                    LucideIcons.chevronUp,
                    'Move ${h.name} up',
                    i > 0 ? () => move(i, i - 1) : null,
                  ),
                  actionIcon(
                    LucideIcons.chevronDown,
                    'Move ${h.name} down',
                    i < store.habits.length - 1 ? () => move(i, i + 1) : null,
                  ),
                ],
              ),
            ),
          gap(18),
          button('Done', () => Navigator.pop(context)),
        ],
      ),
    ),
  );
}
