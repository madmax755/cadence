import 'dart:math' as math;

import 'style.dart';
import 'editor.dart';

class Dashboard extends StatefulWidget {
  final Journal journal;
  final DateTime now;
  const Dashboard(this.journal, this.now, {super.key});
  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  String filter = 'All habits';
  DateTime? past;

  @override
  void didUpdateWidget(Dashboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final selected = past;
    if (selected != null && !selected.isBefore(widget.now)) past = null;
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.journal;
    final date = past ?? widget.now;
    final habits = store.habits.where((h) => h.scheduled(date)).toList();
    final done = habits.where((h) => h.done(date)).length;
    final visible = switch (filter) {
      'Completed' => habits.where((h) => h.done(date)),
      'Remaining' => habits.where((h) => !h.done(date)),
      'Off schedule' => store.habits.where((h) => !h.scheduled(date)),
      _ => habits,
    };
    return LayoutBuilder(
      builder: (c, layout) {
        final w = layout.maxWidth;
        final mobile = w < 600;
        final columns = store.list
            ? 1
            : w >= 974
            ? 3
            : w >= 640
            ? 2
            : 1;
        final spacing = mobile ? 14.0 : 18.0;
        final cardWidth = (w - (columns - 1) * spacing) / columns;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Landscape(
              date: date,
              total: habits.length,
              done: done,
              pick: () async {
                final picked = await showDatePicker(
                  context: c,
                  initialDate: date,
                  firstDate: DateTime(2000),
                  lastDate: widget.now,
                  currentDate: widget.now,
                );
                if (picked != null && mounted) {
                  setState(() {
                    final day = dayOf(picked);
                    past = day.isBefore(widget.now) ? day : null;
                    filter = 'All habits';
                  });
                }
              },
              reset: past == null ? null : () => setState(() => past = null),
            ),
            gap(mobile ? 22 : 30),
            Row(
              children: [
                Expanded(
                  child: Text(
                    mobile ? 'Habits' : 'My habits',
                    style: type(mobile ? 22 : 24, weight: bold),
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Filter habits',
                  color: inset,
                  offset: const Offset(0, 45),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  itemBuilder: (_) => [
                    for (final item in [
                      'All habits',
                      'Remaining',
                      'Completed',
                      'Off schedule',
                    ])
                      PopupMenuItem(
                        value: item,
                        child: Row(
                          children: [
                            Expanded(child: Text(item, style: type(14))),
                            if (item == filter)
                              const Icon(
                                LucideIcons.check,
                                color: accent,
                                size: 16,
                              ),
                          ],
                        ),
                      ),
                  ],
                  onSelected: (s) => setState(() => filter = s),
                  child: Container(
                    height: 38,
                    padding: EdgeInsets.symmetric(horizontal: mobile ? 10 : 13),
                    decoration: box(r: 11),
                    child: Row(
                      children: [
                        if (!mobile) ...[
                          const Icon(
                            LucideIcons.slidersHorizontal,
                            size: 15,
                            color: muted,
                          ),
                          gap(9),
                        ],
                        Text(filter, style: type(13, color: light)),
                        gap(10),
                        const Icon(
                          LucideIcons.chevronDown,
                          size: 15,
                          color: muted,
                        ),
                      ],
                    ),
                  ),
                ),
                gap(10),
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: box(r: 11),
                  child: Row(
                    children: [
                      for (final isList in [false, true])
                        Tap(
                          radius: 8,
                          tip: isList ? 'List view' : 'Grid view',
                          onTap: () {
                            store.list = isList;
                            store.save();
                          },
                          child: Container(
                            width: mobile ? 32 : 36,
                            height: 30,
                            decoration: store.list == isList
                                ? box(
                                    r: 8,
                                    color: const Color(0xff393741),
                                    line: null,
                                  )
                                : null,
                            child: Icon(
                              isList
                                  ? LucideIcons.list
                                  : LucideIcons.layoutGrid,
                              size: 17,
                              color: store.list == isList ? light : faint,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            gap(mobile ? 14 : 18),
            if (visible.isEmpty)
              Container(
                decoration: box(),
                padding: const EdgeInsets.all(26),
                child: Column(
                  children: [
                    Icon(
                      filter == 'Remaining'
                          ? LucideIcons.circleCheck
                          : LucideIcons.sprout,
                      size: 32,
                      color: accent,
                    ),
                    gap(15),
                    Text(
                      store.habits.isEmpty
                          ? 'Start with one small habit'
                          : filter == 'Remaining'
                          ? 'All caught up'
                          : filter == 'All habits'
                          ? 'Nothing scheduled for this day'
                          : 'No matching habits',
                      style: type(18, weight: semi),
                      textAlign: TextAlign.center,
                    ),
                    gap(16),
                    if (filter != 'All habits')
                      button(
                        'Show all habits',
                        () => setState(() => filter = 'All habits'),
                        primary: false,
                      )
                    else if (store.habits.isNotEmpty)
                      button(
                        'View off schedule',
                        () => setState(() => filter = 'Off schedule'),
                        primary: false,
                      )
                    else
                      button(
                        'New habit',
                        () => modal(c, Editor(store)),
                        icon: LucideIcons.plus,
                      ),
                  ],
                ),
              )
            else
              Wrap(
                spacing: spacing,
                runSpacing: store.list ? 10 : spacing,
                children: [
                  for (final h in visible)
                    SizedBox(
                      key: ValueKey(h.id),
                      width: cardWidth - .01,
                      child: HabitCard(h, date, store),
                    ),
                ],
              ),
          ],
        );
      },
    );
  }
}

class Landscape extends StatelessWidget {
  final DateTime date;
  final int total, done;
  final VoidCallback pick;
  final VoidCallback? reset;
  const Landscape({
    super.key,
    required this.date,
    required this.total,
    required this.done,
    required this.pick,
    this.reset,
  });
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, b) {
      final w = b.maxWidth;
      final mobile = w < 600;
      final width = math.min(w - 42, mobile ? 208.0 : 324.0);
      final full = total != 0 && done == total;
      return ClipRRect(
        borderRadius: BorderRadius.circular(21),
        child: Container(
          height: mobile ? 170 : 190,
          decoration: const BoxDecoration(color: Color(0xff1d1838)),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                right: mobile ? (w < 400 ? -36 : 0) : 0,
                top: 0,
                bottom: 0,
                width: math.max(w * .79, 510),
                child: Image.asset(
                  'assets/dusk.png',
                  alignment: mobile
                      ? const Alignment(.64, 0)
                      : const Alignment(0, -.13),
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.high,
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    stops: [0, mobile ? .42 : .21, mobile ? .72 : .58, 1],
                    colors: [
                      const Color(0xff211938),
                      Color(mobile ? 0xee211938 : 0xff211938),
                      const Color(0x151a1532),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
              Positioned(
                left: mobile ? 20 : 34,
                top: 0,
                bottom: 0,
                width: width,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              reset == null
                                  ? 'Today'
                                  : DateFormat('EEE, MMM d').format(date),
                              style: type(
                                mobile ? 31 : 38,
                                weight: bold,
                                height: 1.15,
                              ),
                            ),
                          ),
                        ),
                        if (reset != null)
                          actionIcon(
                            LucideIcons.undo2,
                            'Back to today',
                            reset,
                            color: light,
                          ),
                      ],
                    ),
                    gap(6),
                    Tap(
                      tip: 'Choose date',
                      onTap: pick,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                LucideIcons.calendarDays,
                                size: 15,
                                color: Color(0xffd2c7e9),
                              ),
                              gap(8),
                              Text(
                                DateFormat(
                                  reset == null
                                      ? (mobile ? 'EEE, MMM d' : 'EEEE, MMMM d')
                                      : 'MMM d, y',
                                ).format(date),
                                style: type(
                                  mobile ? 13 : 14,
                                  color: const Color(0xffe2d9f6),
                                ),
                              ),
                              gap(6),
                              const Icon(
                                LucideIcons.chevronDown,
                                size: 14,
                                color: Color(0xffdbceee),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    gap(mobile ? 19 : 24),
                    Row(
                      children: [
                        if (full) ...[
                          const Icon(
                            LucideIcons.sparkles,
                            color: accent,
                            size: 15,
                          ),
                          gap(6),
                        ],
                        Expanded(
                          child: Text(
                            full
                                ? 'All habits completed!'
                                : '$done of $total habits completed',
                            style: type(mobile ? 13 : 14, weight: semi),
                          ),
                        ),
                        Text(
                          '${total == 0 ? 0 : (100 * done / total).round()}%',
                          style: type(
                            mobile ? 13 : 14,
                            color: const Color(0xffceb3ff),
                            weight: bold,
                          ),
                        ),
                      ],
                    ),
                    gap(10),
                    Row(
                      children: [
                        for (
                          int i = 0;
                          i < math.max(1, math.min(24, total));
                          i++
                        ) ...[
                          if (i > 0) gap(5),
                          Expanded(
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 350),
                              height: 7,
                              decoration: box(
                                color:
                                    (total <= 24
                                        ? i < done
                                        : i < 24 * done / total)
                                    ? const Color(0xffb599ff)
                                    : const Color(0x38dad0ff),
                                r: 5,
                                line: null,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              IgnorePointer(
                child: DecoratedBox(
                  decoration: box(
                    color: Colors.transparent,
                    r: 21,
                    line: const Color(0x24ece4ff),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class HabitCard extends StatelessWidget {
  final Habit habit;
  final DateTime date;
  final Journal store;
  const HabitCard(this.habit, this.date, this.store, {super.key});
  @override
  Widget build(BuildContext context) {
    final streak = habit.streak(date);
    final list = store.list;
    return Container(
      decoration: box(),
      child: Tap(
        radius: 18,
        onTap: () => modal(context, Details(habit, store, date)),
        child: Padding(
          padding: EdgeInsets.fromLTRB(19, list ? 14 : 19, 19, list ? 14 : 16),
          child: Column(
            children: [
              Row(
                children: [
                  habitBadge(habit),
                  gap(12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          habit.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type(17, weight: semi, space: -.4),
                        ),
                        gap(4),
                        Row(
                          children: [
                            Icon(
                              LucideIcons.flame,
                              color: habit.tint,
                              size: 14,
                            ),
                            gap(5),
                            Text(
                              habit.weeklyGoal == null
                                  ? '$streak day streak'
                                  : '${habit.weekProgress(date)}/${habit.weeklyGoal} this week',
                              style: type(
                                13,
                                color: habit.tint,
                                weight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (list && MediaQuery.sizeOf(context).width > 680) ...[
                    SizedBox(
                      width: 252,
                      child: Heatmap(habit, date, weeks: 32, labels: false),
                    ),
                    gap(40),
                  ],
                  gap(6),
                  CheckButton(
                    checked: habit.done(date),
                    habit: habit,
                    tap: () => store.check(habit, date),
                  ),
                ],
              ),
              if (!list) ...[gap(20), Heatmap(habit, date, weeks: store.weeks)],
            ],
          ),
        ),
      ),
    );
  }
}

class CheckButton extends StatefulWidget {
  final bool checked;
  final Habit habit;
  final VoidCallback tap;
  const CheckButton({
    super.key,
    required this.checked,
    required this.habit,
    required this.tap,
  });
  @override
  State<CheckButton> createState() => _CheckButtonState();
}

class _CheckButtonState extends State<CheckButton>
    with SingleTickerProviderStateMixin {
  late final anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );
  @override
  void dispose() {
    anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tint = widget.habit.tint;
    final checked = widget.checked;
    return Tap(
      radius: 24,
      tip: '${checked ? "Undo" : "Check in"} ${widget.habit.name}',
      onTap: () {
        if (!checked && !MediaQuery.disableAnimationsOf(context)) {
          anim.forward(from: 0);
        }
        widget.tap();
      },
      child: CustomPaint(
        foregroundPainter: _Burst(anim, tint),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: checked ? tint : tint.withValues(alpha: .085),
            border: Border.all(
              color: checked ? tint : tint.withValues(alpha: .42),
              width: 1.4,
            ),
          ),
          child: Icon(
            checked ? LucideIcons.check600 : LucideIcons.plus,
            size: 22,
            color: checked ? const Color(0xff13151a) : tint,
          ),
        ),
      ),
    );
  }
}

class _Burst extends CustomPainter {
  final Animation<double> animation;
  final Color color;
  _Burst(this.animation, this.color) : super(repaint: animation);
  @override
  void paint(Canvas canvas, Size size) {
    final v = animation.value;
    if (v == 0 || v == 1) return;
    final brush = Paint()..color = color.withValues(alpha: 1 - v);
    for (int i = 0; i < 12; i++) {
      final delta = Offset.fromDirection(
        i * math.pi / 6,
        20 + Curves.easeOut.transform(v) * (i.isEven ? 15 : 22),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: size.center(delta),
            width: 5 - 3 * v,
            height: 5 - 3 * v,
          ),
          const Radius.circular(1),
        ),
        brush,
      );
    }
  }

  @override
  bool shouldRepaint(_Burst oldDelegate) => oldDelegate.color != color;
}

class Heatmap extends StatelessWidget {
  final Habit habit;
  final DateTime end;
  final int weeks;
  final bool labels;
  const Heatmap(
    this.habit,
    this.end, {
    this.weeks = 24,
    this.labels = true,
    super.key,
  });
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (c, b) {
      final pitch = b.maxWidth / weeks;
      final spacing = (pitch * .22).clamp(1.4, 3.6);
      final start = shift(end, 1 - end.weekday - 7 * (weeks - 1));
      return Column(
        children: [
          Semantics(
            label: '$weeks weeks of ${habit.name} activity',
            child: CustomPaint(
              size: Size(b.maxWidth, 7 * pitch - spacing),
              painter: _Squares(habit, start, end, weeks, pitch, spacing),
            ),
          ),
          if (labels) ...[
            gap(10),
            SizedBox(
              height: 16,
              child: Stack(
                children: [
                  for (int i = 0; i < weeks - 1; i++)
                    if (shift(start, i * 7).day <= 7 &&
                        i * pitch < b.maxWidth - 23)
                      Positioned(
                        left: i * pitch,
                        child: Text(
                          DateFormat('MMM').format(shift(start, i * 7)),
                          style: type(11.5, color: faint),
                        ),
                      ),
                ],
              ),
            ),
          ],
        ],
      );
    },
  );
}

class _Squares extends CustomPainter {
  final Habit habit;
  final DateTime start, end;
  final int weeks;
  final double pitch, spacing;
  _Squares(
    this.habit,
    this.start,
    this.end,
    this.weeks,
    this.pitch,
    this.spacing,
  );
  @override
  void paint(Canvas canvas, Size size) {
    final brush = Paint();
    const empty = Color(0xff303038);
    int run = 0;
    for (int i = 0; i < weeks * 7; i++) {
      final d = shift(start, i);
      final complete = habit.done(d);
      if (complete) {
        run++;
      } else if (habit.scheduled(d)) {
        run = 0;
      }
      brush.color = d.isAfter(end)
          ? const Color(0xff23232b)
          : complete
          ? Color.lerp(
              empty,
              habit.tint,
              run == 1 && d != end
                  ? 0.63
                  : run == 2 && d != end
                  ? 0.83
                  : 1,
            )!
          : empty;
      final rect = Rect.fromLTWH(
        (i ~/ 7) * pitch,
        (i % 7) * pitch,
        pitch - spacing,
        pitch - spacing,
      );
      final tile = RRect.fromRectAndRadius(
        rect,
        Radius.circular((pitch - spacing) * .23),
      );
      canvas.drawRRect(tile, brush);
      if (d == end && !complete) {
        canvas.drawRRect(
          tile,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.3
            ..color = habit.tint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_Squares old) => true;
}
