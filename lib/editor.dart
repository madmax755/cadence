import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoDatePicker, CupertinoDatePickerMode, showCupertinoModalPopup;

import 'style.dart';

class Editor extends StatefulWidget {
  final Journal store;
  final Habit? habit;
  const Editor(this.store, {super.key, this.habit});
  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  late final name = TextEditingController(text: widget.habit?.name);
  late int icon = widget.habit?.icon ?? 0, color = widget.habit?.color ?? 0;
  late final days = {
    ...?widget.habit?.days,
    if (widget.habit == null) ...allDays,
  };
  late bool reminderEnabled = widget.habit?.reminderEnabled ?? false;
  late TimeOfDay reminderTime = TimeOfDay(
    hour: widget.habit?.reminderHour ?? 9,
    minute: widget.habit?.reminderMinute ?? 0,
  );
  bool requestingPermission = false;
  String? reminderError;
  String? error;
  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> toggleReminder(bool enabled) async {
    if (!enabled) {
      setState(() => reminderEnabled = false);
      return;
    }
    setState(() {
      requestingPermission = true;
      reminderError = null;
    });
    var granted = false;
    String? message;
    try {
      granted = await widget.store.reminderScheduler!.requestPermission();
      if (!granted) {
        message = 'Allow Cadence notifications in device settings to enable reminders.';
      }
    } catch (_) {
      message = 'Could not request notification permission. Try again.';
    }
    if (!mounted) return;
    setState(() {
      requestingPermission = false;
      reminderEnabled = granted;
      reminderError = message;
    });
  }

  Future<void> pickReminderTime() async {
    final selected = Journal.ios
        ? await showCupertinoModalPopup<TimeOfDay>(
            context: context,
            builder: (context) {
              var selection = reminderTime;
              return ColoredBox(
                color: panel,
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text('Cancel'),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(context, selection),
                            child: const Text('Done'),
                          ),
                        ],
                      ),
                      SizedBox(
                        height: 216,
                        child: CupertinoDatePicker(
                          mode: CupertinoDatePickerMode.time,
                          initialDateTime: DateTime(
                            2000,
                            1,
                            1,
                            selection.hour,
                            selection.minute,
                          ),
                          use24hFormat: MediaQuery.alwaysUse24HourFormatOf(
                            context,
                          ),
                          onDateTimeChanged: (date) =>
                              selection = TimeOfDay.fromDateTime(date),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          )
        : await showTimePicker(context: context, initialTime: reminderTime);
    if (mounted && selected != null) {
      setState(() => reminderTime = selected);
    }
  }

  void submit() {
    if (requestingPermission) return;
    if (name.text.trim().isEmpty) {
      setState(() => error = 'Give your habit a name.');
      return;
    }
    if (days.isEmpty) {
      setState(() => error = 'Choose at least one day.');
      return;
    }
    final h = widget.store.habits
        .where((e) => e.id == widget.habit?.id)
        .firstOrNull;
    if (h == null) {
      widget.store.habits.insert(
        0,
        Habit(
          id: DateTime.now().microsecondsSinceEpoch.toString(),
          name: name.text.trim(),
          icon: icon,
          color: color,
          days: days,
          start: today(),
          reminderEnabled: reminderEnabled,
          reminderHour: reminderTime.hour,
          reminderMinute: reminderTime.minute,
        ),
      );
    } else {
      h
        ..name = name.text.trim()
        ..icon = icon
        ..color = color
        ..days = days
        ..reminderEnabled = reminderEnabled
        ..reminderHour = reminderTime.hour
        ..reminderMinute = reminderTime.minute
        ..sample = false;
    }
    widget.store.save();
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final tint = Color(palette[color]);
    return Sheet(
      widget.habit == null ? 'New habit' : 'Edit habit',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: name,
            maxLength: 36,
            autofocus: widget.habit == null,
            textCapitalization: TextCapitalization.sentences,
            onSubmitted: (_) => submit(),
            decoration: InputDecoration(
              prefixIcon: Icon(glyphs[icon], color: tint),
              hintText: 'Habit name',
              counterText: '',
            ),
          ),
          gap(22),
          Text('Color', style: type(14, weight: semi)),
          gap(12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (int i = 0; i < palette.length; i++)
                Flexible(
                  child: Tap(
                    onTap: () => setState(() => color = i),
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: Color(palette[i]),
                        shape: BoxShape.circle,
                      ),
                      child: color == i
                          ? const Icon(LucideIcons.check, size: 17, color: dark)
                          : null,
                    ),
                  ),
                ),
            ],
          ),
          gap(22),
          Text('Icon', style: type(14, weight: semi)),
          gap(12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (int i = 0; i < glyphs.length; i++)
                Tap(
                  onTap: () => setState(() => icon = i),
                  child: Container(
                    height: 40,
                    width: 40,
                    decoration: box(
                      r: 11,
                      line: i == icon ? tint : null,
                      color: i == icon ? tint.withValues(alpha: .12) : inset,
                    ),
                    child: Icon(
                      glyphs[i],
                      size: 21,
                      color: icon == i ? tint : muted,
                    ),
                  ),
                ),
            ],
          ),
          gap(20),
          Row(
            children: [
              Text('Repeat', style: type(14, weight: semi)),
              const Spacer(),
              TextButton(
                onPressed: () => setState(() => days.addAll(allDays)),
                child: const Text('Every day'),
              ),
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (int i = 1; i <= 7; i++)
                Flexible(
                  child: Tap(
                    onTap: () => setState(() {
                      if (!days.remove(i)) days.add(i);
                    }),
                    child: Container(
                      width: 41,
                      height: 39,
                      alignment: Alignment.center,
                      decoration: box(
                        r: 12,
                        line: null,
                        color: days.contains(i) ? tint : inset,
                      ),
                      child: Text(
                        'MTWTFSS'[i - 1],
                        style: type(
                          14,
                          weight: semi,
                          color: days.contains(i) ? dark : muted,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (widget.store.reminderScheduler != null) ...[
            gap(16),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('Daily reminder'),
              value: reminderEnabled,
              onChanged: requestingPermission ? null : toggleReminder,
            ),
            if (reminderEnabled)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: pickReminderTime,
                  icon: const Icon(LucideIcons.clock, size: 18),
                  label: Text('Reminder time: ${reminderTime.format(context)}'),
                ),
              ),
            if (reminderError != null)
              Text(
                reminderError!,
                style: type(14, color: const Color(0xffff948b)),
              ),
          ],
          if (error != null) ...[
            gap(12),
            Text(error!, style: type(14, color: const Color(0xffff948b))),
          ],
          gap(24),
          button(
            widget.habit == null ? 'Create habit' : 'Save changes',
            submit,
          ),
        ],
      ),
    );
  }
}

class Details extends StatefulWidget {
  final Habit habit;
  final Journal store;
  final DateTime date;
  final bool archived;
  const Details(
    this.habit,
    this.store,
    this.date, {
    super.key,
    this.archived = false,
  });
  @override
  State<Details> createState() => _DetailsState();
}

class _DetailsState extends State<Details> {
  late DateTime month = DateTime.utc(widget.date.year, widget.date.month);
  @override
  Widget build(BuildContext context) {
    final h = widget.store.habits.firstWhere(
      (v) => v.id == widget.habit.id,
      orElse: () => widget.habit,
    );
    final now = today();
    final next = DateTime.utc(month.year, month.month + 1);
    final cells = (month.weekday - 1) + shift(next, -1).day;
    return Sheet(
      h.name,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              for (final stat in [
                (h.streak(now), 'Streak'),
                (h.best(now), 'Best'),
                (h.log.length, 'Total days'),
              ])
                Column(
                  children: [
                    Text(
                      '${stat.$1}',
                      style: type(25, color: h.tint, weight: bold),
                    ),
                    Text(stat.$2, style: type(13, color: muted)),
                  ],
                ),
            ],
          ),
          if (h.description?.isNotEmpty == true) ...[
            gap(14),
            Text(h.description!, style: type(14, color: muted, height: 1.4)),
          ],
          if (h.weeklyGoal != null || h.dailyGoal > 1) ...[
            gap(14),
            Text(
              h.weeklyGoal != null
                  ? 'This week · ${h.weekProgress(now)} of ${h.weeklyGoal} days'
                  : 'HabitKit goal · ${h.dailyGoal} per day',
              style: type(14, color: h.tint),
              textAlign: TextAlign.center,
            ),
          ],
          gap(16),
          const Divider(color: border),
          Row(
            children: [
              actionIcon(
                LucideIcons.chevronLeft,
                'Previous month',
                month.year > 2000 || month.month > 1
                    ? () => setState(
                        () => month = DateTime.utc(month.year, month.month - 1),
                      )
                    : null,
              ),
              Expanded(
                child: Text(
                  DateFormat('MMMM y').format(month),
                  style: type(16, weight: semi),
                  textAlign: TextAlign.center,
                ),
              ),
              actionIcon(
                LucideIcons.chevronRight,
                'Next month',
                next.isAfter(now) ? null : () => setState(() => month = next),
              ),
            ],
          ),
          gap(10),
          Row(
            children: [
              for (final day in 'MTWTFSS'.split(''))
                Expanded(
                  child: Center(
                    child: Text(day, style: type(12, color: faint)),
                  ),
                ),
            ],
          ),
          gap(8),
          GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 5,
            mainAxisSpacing: 5,
            children: [
              for (int i = 0; i < cells; i++)
                if (i < month.weekday - 1)
                  const SizedBox.shrink()
                else
                  dayCell(h, shift(month, i - month.weekday + 1), now),
            ],
          ),
          gap(16),
          Text(
            widget.archived
                ? 'Restore this habit to edit check-ins.'
                : 'Tap a date to add or undo a check-in.',
            style: type(13, color: muted),
            textAlign: TextAlign.center,
          ),
          if (!widget.archived) ...[
            gap(22),
            button(
              h.done(now) ? 'Undo today' : 'Check in today',
              () => setState(() => widget.store.check(h, now)),
              icon: h.done(now) ? LucideIcons.undo2 : LucideIcons.check,
              color: h.tint,
            ),
            gap(10),
            Row(
              children: [
                Expanded(
                  child: button(
                    'Edit habit',
                    () async {
                      await modal(context, Editor(widget.store, habit: h));
                      if (mounted) setState(() {});
                    },
                    primary: false,
                    icon: LucideIcons.pencil,
                  ),
                ),
                gap(10),
                actionIcon(LucideIcons.archive, 'Archive habit', () {
                  widget.store.habits.remove(h);
                  widget.store.archived.add(h);
                  widget.store.save();
                  Navigator.pop(context);
                }, side: 44),
                actionIcon(
                  LucideIcons.trash2,
                  'Delete habit',
                  () async {
                    if (await confirm(
                          context,
                          'Delete ${h.name}?',
                          'This will permanently remove this habit and all its check-ins.',
                          'Delete habit',
                        ) &&
                        context.mounted) {
                      widget.store.habits.removeWhere(
                        (item) => item.id == h.id,
                      );
                      widget.store.save();
                      Navigator.pop(context);
                    }
                  },
                  color: const Color(0xffff9095),
                  side: 44,
                ),
              ],
            ),
          ],
        ],
      ),
      leading: habitBadge(h),
    );
  }

  Widget dayCell(Habit h, DateTime d, DateTime now) {
    final done = h.done(d), future = d.isAfter(now);
    return Tap(
      tip: DateFormat.yMMMd().format(d),
      onTap: future || widget.archived
          ? null
          : () => setState(() => widget.store.check(h, d)),
      child: Container(
        alignment: Alignment.center,
        decoration: box(
          r: 10,
          color: done
              ? h.tint
              : future
              ? Colors.transparent
              : inset,
          line: d == now ? h.tint : null,
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${d.day}',
                style: type(
                  14,
                  color: done
                      ? dark
                      : future
                      ? faint.withValues(alpha: .38)
                      : h.scheduled(d)
                      ? light
                      : faint,
                ),
              ),
              if (h.count(d) > 1)
                Text(
                  '×${h.count(d)}',
                  style: type(10, color: dark, weight: bold),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
