import 'dart:math' as math;

import 'style.dart';

class ChecklistCard extends StatelessWidget {
  final Journal store;
  final DateTime now;
  final VoidCallback onPin;
  const ChecklistCard(this.store, this.now, {super.key, required this.onPin});

  @override
  Widget build(BuildContext context) {
    final habits = store.checklist;
    final count = habits.where((h) => h.done(now)).length;
    final preview = Container(
      alignment: Alignment.center,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        image: const DecorationImage(
          image: AssetImage('assets/dusk.png'),
          fit: BoxFit.cover,
          alignment: Alignment(.6, 0),
        ),
      ),
      child: Container(
        width: 440,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: box(
          color: const Color(0xfa19191f),
          r: 22,
          line: const Color(0xff40384f),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 28,
              child: Row(
                children: [
                  Expanded(
                    child: Text('Checklist', style: type(15, weight: bold)),
                  ),
                  Text(
                    '$count / ${habits.length}',
                    style: type(14, weight: semi, color: accent),
                  ),
                ],
              ),
            ),
            if (habits.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 22),
                child: Text(
                  store.habits.isEmpty
                      ? 'Create a habit to start'
                      : 'Choose habits below',
                  style: type(14, color: muted),
                ),
              )
            else
              SizedBox(
                height: math.min(8, habits.length) * 28.0,
                child: ListView.builder(
                  primary: false,
                  padding: EdgeInsets.zero,
                  itemExtent: 28,
                  itemCount: habits.length,
                  itemBuilder: (context, i) {
                    final h = habits[i];
                    final checked = h.done(now);
                    return Semantics(
                      label: h.name,
                      checked: checked,
                      child: Tap(
                        key: ValueKey('checklist-${h.id}'),
                        tip: h.name,
                        onTap: () => store.check(h, now),
                        child: Row(
                          children: [
                            Icon(h.glyph, size: 18, color: h.tint),
                            gap(9),
                            Expanded(child: _History(h, now)),
                            gap(9),
                            _Box(checked, h.tint, size: 18),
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
    final controls = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Habit checklist', style: type(20, weight: semi)),
        gap(6),
        Text(
          'Each square is one day, ending with yesterday. Widen the widget to see more days. Tap a row to check in or undo today.',
          style: type(14, color: muted, height: 1.5),
        ),
        if (store.habits.isNotEmpty) ...[
          gap(16),
          button(
            'Choose habits & order',
            () => modal(context, ChecklistEditor(store)),
            primary: false,
            icon: LucideIcons.slidersHorizontal,
          ),
          if (Journal.android) ...[
            gap(10),
            button(
              'Add to home screen',
              habits.isEmpty ? null : onPin,
              icon: LucideIcons.plus,
            ),
          ],
        ],
      ],
    );
    return Container(
      decoration: box(),
      padding: const EdgeInsets.all(18),
      child: LayoutBuilder(
        builder: (context, b) => b.maxWidth < 700
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [preview, gap(18), controls],
              )
            : Row(
                children: [
                  Expanded(child: preview),
                  gap(28),
                  Expanded(child: controls),
                  gap(12),
                ],
              ),
      ),
    );
  }
}

class _History extends StatelessWidget {
  final Habit habit;
  final DateTime now;
  const _History(this.habit, this.now);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final count = math.max(1, ((constraints.maxWidth + 2) / 11).floor());
      return Row(
        textDirection: TextDirection.ltr,
        spacing: 2,
        children: [
          for (var offset = -count; offset < 0; offset++)
            Expanded(
              child: Container(
                height: 9,
                decoration: box(
                  r: 2,
                  color: habit.done(shift(now, offset))
                      ? habit.tint
                      : const Color(0xff383740),
                  line: null,
                ),
              ),
            ),
        ],
      );
    },
  );
}

class _Box extends StatelessWidget {
  final bool checked;
  final Color tint;
  final double size;
  const _Box(this.checked, this.tint, {this.size = 22});
  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 160),
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: checked ? tint : Colors.transparent,
      borderRadius: BorderRadius.circular(size * .27),
      border: Border.all(color: tint, width: 1.7),
    ),
    child: checked
        ? Icon(LucideIcons.check600, color: bg, size: size - 6)
        : null,
  );
}

class ChecklistEditor extends StatefulWidget {
  final Journal store;
  const ChecklistEditor(this.store, {super.key});
  @override
  State<ChecklistEditor> createState() => _ChecklistEditorState();
}

class _ChecklistEditorState extends State<ChecklistEditor> {
  late final order = widget.store.checklistOrder;
  late final hidden = {
    for (final h in order)
      if (!widget.store.included(h.id)) h.id,
  };
  @override
  Widget build(BuildContext context) {
    final included = order.length - hidden.length;
    return Dialog(
      backgroundColor: panel,
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 22),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Habit checklist',
                      style: type(21, weight: bold),
                    ),
                  ),
                  actionIcon(
                    LucideIcons.x,
                    'Cancel',
                    () => Navigator.pop(context),
                  ),
                ],
              ),
              gap(4),
              Text(
                'Tick the habits to include. Drag the handles to change their order.',
                style: type(14, color: muted, height: 1.5),
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '$included of ${order.length} selected',
                      style: type(13, color: accent),
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      if (hidden.isEmpty) {
                        hidden.addAll(order.map((h) => h.id));
                      } else {
                        hidden.clear();
                      }
                    }),
                    child: Text(hidden.isEmpty ? 'Clear all' : 'Select all'),
                  ),
                ],
              ),
              Flexible(
                child: ReorderableListView.builder(
                  itemCount: order.length,
                  shrinkWrap: true,
                  buildDefaultDragHandles: false,
                  onReorderItem: (from, to) =>
                      setState(() => order.insert(to, order.removeAt(from))),
                  itemBuilder: (context, i) {
                    final h = order[i];
                    final selected = !hidden.contains(h.id);
                    return Container(
                      key: ValueKey(h.id),
                      decoration: const BoxDecoration(
                        border: Border(top: BorderSide(color: border)),
                      ),
                      child: Row(
                        children: [
                          ReorderableDragStartListener(
                            index: i,
                            key: ValueKey('handle-${h.id}'),
                            child: const MouseRegion(
                              cursor: SystemMouseCursors.grab,
                              child: SizedBox(
                                width: 36,
                                height: 56,
                                child: Icon(
                                  LucideIcons.gripVertical,
                                  size: 18,
                                  color: faint,
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: Semantics(
                              checked: selected,
                              child: Tap(
                                key: ValueKey('include-${h.id}'),
                                onTap: () => setState(() {
                                  if (!hidden.remove(h.id)) hidden.add(h.id);
                                }),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 10,
                                    horizontal: 4,
                                  ),
                                  child: Row(
                                    children: [
                                      habitBadge(h, size: 34),
                                      gap(10),
                                      Expanded(
                                        child: Text(
                                          h.name,
                                          style: type(
                                            14,
                                            color: selected ? light : faint,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      gap(10),
                                      _Box(selected, selected ? accent : faint),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              gap(14),
              button('Save checklist', () {
                widget.store.configureChecklist(order, hidden);
                Navigator.pop(context);
              }, icon: LucideIcons.check),
            ],
          ),
        ),
      ),
    );
  }
}
