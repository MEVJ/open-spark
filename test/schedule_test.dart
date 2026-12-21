import 'package:open_spark/src/data/schedule.dart';
import 'package:test/test.dart';

ScheduledTask _task({
  int minute = 7 * 60,
  Set<int> days = ScheduledTask.everyDay,
  bool isOn = true,
  String id = 'a',
}) => ScheduledTask(
  id: id,
  prompt: 'News',
  minute: minute,
  days: days,
  isOn: isOn,
);

void main() {
  // A Monday.
  final now = DateTime(2026, 12, 21, 12, 30);
  TaskRun ran(DateTime time, [String? error]) =>
      TaskRun(handled: time, error: error);

  test('finds the last and next time', () {
    expect(_task().lastTime(now), DateTime(2026, 12, 21, 7));
    expect(_task().nextTime(now), DateTime(2026, 12, 22, 7));
    expect(_task(minute: 13 * 60).lastTime(now), DateTime(2026, 12, 20, 13));
    expect(_task(minute: 13 * 60).nextTime(now), DateTime(2026, 12, 21, 13));
    // The minute itself has begun.
    expect(
      _task().lastTime(DateTime(2026, 12, 21, 7)),
      DateTime(2026, 12, 21, 7),
    );
    // Only on Mondays, a week apart, and over the end of the year.
    expect(_task(days: {1}).nextTime(now), DateTime(2026, 12, 28, 7));
    expect(
      _task(days: {1}, minute: 780).lastTime(now),
      DateTime(2026, 12, 14, 13),
    );
    expect(
      _task(days: {5}).nextTime(DateTime(2026, 12, 31, 9)),
      DateTime(2027, 1, 1, 7),
    );
    expect(_task(days: {}).nextTime(now), isNull);
  });

  test('runs once however many times were missed', () {
    final task = _task();
    expect(
      dueTime(task, ran(DateTime(2026, 12, 15, 7)), now),
      DateTime(2026, 12, 21, 7),
    );
    expect(dueTime(task, ran(DateTime(2026, 12, 21, 7)), now), isNull);
    // Created at noon, so this morning doesn't count.
    expect(dueTime(task, ran(DateTime(2026, 12, 21, 12)), now), isNull);
    expect(dueTime(_task(isOn: false), ran(DateTime(2026)), now), isNull);
    expect(dueTime(task, null, now), isNull);
  });

  test('knows when to wake up', () {
    final done = ran(DateTime(2026, 12, 21, 7)),
        old = DateTime(2026, 12, 20, 7);
    expect(nextWake([_task()], {'a': done}, now), DateTime(2026, 12, 22, 7));
    expect(
      nextWake(
        [_task(), _task(id: 'b', minute: 900)],
        {'a': done, 'b': done},
        now,
      ),
      DateTime(2026, 12, 21, 15),
    );
    expect(nextWake([_task()], {'a': ran(old)}, now), now);
    // The server was off: again in a while, but not all day.
    expect(
      nextWake([_task()], {'a': ran(old, 'Off')}, now),
      now.add(retryAfter),
    );
    final late = DateTime(2026, 12, 21, 20);
    expect(
      nextWake([_task()], {'a': ran(old, 'Off')}, late),
      DateTime(2026, 12, 22, 7),
    );
    expect(nextWake([_task(isOn: false)], {'a': done}, now), isNull);
    expect(nextWake([], {}, now), isNull);
  });

  test('is saved and described', () {
    const task = ScheduledTask(
      id: 'a',
      prompt: 'Line one\nmore',
      minute: 5,
      days: {1, 3},
      presetId: 'p',
      isResearch: true,
      allowed: {'s'},
      isOn: false,
    );
    expect(ScheduledTask.fromJson(task.toJson()).toJson(), task.toJson());
    expect(task.name, 'Line one');
    expect(task.daysText, 'Mon, Wed');
    expect(_task().daysText, 'Every day');
    expect(_task(days: {5, 4, 3, 2, 1}).daysText, 'Weekdays');
    expect(_task(days: {7, 6}).daysText, 'Weekends');
  });
}
