/// A repeat at local wall-clock time. A null weekday means every day.
typedef HabitReminder = ({
  String habitId,
  String name,
  int hour,
  int minute,
  int? weekday,
});

enum ReminderStatus { ready, permissionRequired, limitReached, failed }

abstract interface class ReminderScheduler {
  Future<bool> requestPermission();
  Future<ReminderStatus> sync(Set<HabitReminder> reminders);
}
