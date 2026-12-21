import 'models.dart';

/// Something the model does by itself at a time of day.
class ScheduledTask {
  const ScheduledTask({
    required this.id,
    required this.prompt,
    required this.minute,
    this.days = everyDay,
    this.presetId,
    this.isResearch = false,
    this.allowed = const {},
    this.isOn = true,
  });

  static const everyDay = {1, 2, 3, 4, 5, 6, 7};

  final String id;
  final String prompt;

  /// Minutes since midnight, in the time zone of the device.
  final int minute;

  /// From 1 for Monday to 7 for Sunday.
  final Set<int> days;
  final String? presetId;
  final bool isResearch;

  /// Tool servers whose tools may run without asking, as nobody is there to
  /// answer. Without this, a task only uses tools set to "Always".
  final Set<String> allowed;
  final bool isOn;

  String get name {
    final line = prompt.trim().split('\n').first;
    return line.length > 50 ? '${line.substring(0, 50).trimRight()}…' : line;
  }

  /// The latest time up to [now], or null if no day is chosen.
  DateTime? lastTime(DateTime now) => _find(now, -1);

  /// The first time after [now].
  DateTime? nextTime(DateTime now) => _find(now, 1);

  DateTime? _find(DateTime now, int step) {
    for (var i = 0; i <= 7; i++) {
      // Counting days this way stays right when the clocks change.
      final time = DateTime(now.year, now.month, now.day + i * step, 0, minute);
      if (days.contains(time.weekday) && time.isAfter(now) == step > 0) {
        return time;
      }
    }
    return null;
  }

  String get daysText {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    bool isExactly(Set<int> other) =>
        days.length == other.length && days.containsAll(other);
    if (isExactly(everyDay)) return 'Every day';
    if (isExactly(const {1, 2, 3, 4, 5})) return 'Weekdays';
    if (isExactly(const {6, 7})) return 'Weekends';
    return [
      for (final (i, name) in names.indexed)
        if (days.contains(i + 1)) name,
    ].join(', ');
  }

  ScheduledTask turned({required bool on}) => ScheduledTask(
    id: id,
    prompt: prompt,
    minute: minute,
    days: days,
    presetId: presetId,
    isResearch: isResearch,
    allowed: allowed,
    isOn: on,
  );

  Json toJson() => {
    'id': id,
    'prompt': prompt,
    'minute': minute,
    'days': [...days],
    'preset': presetId,
    'research': isResearch,
    'allowed': [...allowed],
    'on': isOn,
  };

  factory ScheduledTask.fromJson(Json j) => ScheduledTask(
    id: j['id'] as String,
    prompt: j['prompt'] as String,
    minute: j['minute'] as int,
    days: {...(j['days'] as List).cast<int>()},
    presetId: j['preset'] as String?,
    isResearch: j['research'] == true,
    allowed: {...(j['allowed'] as List? ?? const []).cast<String>()},
    isOn: j['on'] != false,
  );
}

/// What is known about the runs of a task.
class TaskRun {
  const TaskRun({required this.handled, this.error});

  /// The time up to which the task needs no run.
  final DateTime handled;

  /// Why it couldn't run, until it works.
  final String? error;

  Json toJson() => {'handled': handled.millisecondsSinceEpoch, 'error': error};

  factory TaskRun.fromJson(Json j) => TaskRun(
    handled: DateTime.fromMillisecondsSinceEpoch(j['handled'] as int),
    error: j['error'] as String?,
  );
}

/// A server that can't be reached is tried again after this long.
const retryAfter = Duration(minutes: 30);

/// Later than this, a missed task waits until the app is opened.
const retryFor = Duration(hours: 6);

/// The time that [task] still has to run for, or null. However many times were
/// missed, it runs once.
DateTime? dueTime(ScheduledTask task, TaskRun? run, DateTime now) {
  if (!task.isOn) return null;
  final last = task.lastTime(now);
  return last != null && run != null && last.isAfter(run.handled) ? last : null;
}

/// When the device should wake the app next, or null.
DateTime? nextWake(
  List<ScheduledTask> tasks,
  Map<String, TaskRun> runs,
  DateTime now,
) {
  DateTime? first;
  for (final task in tasks) {
    if (!task.isOn) continue;
    final run = runs[task.id];
    final due = dueTime(task, run, now);
    final time = due == null || now.difference(due) > retryFor
        ? task.nextTime(now)
        : run?.error == null
        ? now
        : now.add(retryAfter);
    if (time != null && (first == null || time.isBefore(first))) first = time;
  }
  return first;
}
