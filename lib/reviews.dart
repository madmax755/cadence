import 'style.dart';

const prompts = [
  'Review my week',
  'What should I focus on?',
  'Find my longest streak',
];
String localReport(Journal store, DateTime date, String topic) {
  if (store.habits.isEmpty) {
    return 'Add your first habit and check in to start your review.';
  }
  final entries = [
    for (final h in store.habits)
      (h: h, week: h.stats(date, 7), streak: h.streak(date)),
  ];
  if (topic == prompts.last) {
    entries.sort((a, b) => b.streak.compareTo(a.streak));
    final top = entries.first;
    if (top.streak == 0) {
      return 'No active streaks yet. Pick one small habit to start today.';
    }
    return '${top.h.name} has your longest active streak at ${top.streak} scheduled ${top.streak == 1 ? "day" : "days"}. ${top.h.done(date)
        ? "You’ve already checked it off today."
        : top.h.scheduled(date)
        ? "Check in today to keep it going."
        : "Today is a rest day for this habit."}';
  }
  if (topic == prompts[1]) {
    final open = entries
        .where((e) => e.h.scheduled(date) && !e.h.done(date))
        .toList();
    if (open.isEmpty) {
      return 'Nothing left on today’s list. Choose a time for your first habit tomorrow while today’s routine is fresh.';
    }
    open.sort(
      (a, b) => (a.week.hits / a.week.due).compareTo(b.week.hits / b.week.due),
    );
    final first = open.first;
    return 'Start with ${first.h.name}. It’s one of ${open.length} remaining today, with ${first.week.hits} of ${first.week.due} check-ins this week. Try a two-minute version right after your next break.';
  }
  final hits = entries.fold(0, (n, e) => n + e.week.hits),
      due = entries.fold(0, (n, e) => n + e.week.due);
  final previous = store.habits.map((h) => h.stats(shift(date, -7), 7));
  final oldDue = previous.fold(0, (n, e) => n + e.due),
      oldHits = previous.fold(0, (n, e) => n + e.hits);
  final rate = due == 0 ? 0 : (100 * hits / due).round();
  final change = oldDue == 0 ? 0 : rate - (100 * oldHits / oldDue).round();
  return 'You completed $hits of $due scheduled habits in the last seven days ($rate%). ${oldDue == 0
      ? ""
      : change == 0
      ? "That matches the previous week."
      : "That’s ${change.abs()} percentage points ${change > 0 ? "above" : "below"} the previous week."}\n\n${localReport(store, date, prompts[1])}';
}

class Reviews extends StatelessWidget {
  final Journal store;
  final DateTime date;
  final String? topic;
  final ValueChanged<String> onSelect;

  const Reviews(this.store, this.date, this.topic, this.onSelect, {super.key});

  @override
  Widget build(BuildContext context) {
    final selected = topic;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 770),
        child: Container(
          decoration: box(),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: 135,
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.all(24),
                decoration: const BoxDecoration(
                  image: DecorationImage(
                    image: AssetImage('assets/dusk.png'),
                    fit: BoxFit.cover,
                  ),
                ),
                child: Text('Reviews', style: type(30, weight: bold)),
              ),
              Padding(
                padding: const EdgeInsets.all(22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final prompt in prompts)
                          button(
                            prompt,
                            () => onSelect(prompt),
                            primary: prompt == selected,
                          ),
                      ],
                    ),
                    if (selected != null) ...[
                      gap(20),
                      SelectableText(
                        localReport(store, date, selected),
                        style: type(15, height: 1.65),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
