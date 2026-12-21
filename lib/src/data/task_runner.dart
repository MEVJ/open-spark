import 'dart:async';

import 'app_state.dart';
import 'database.dart';
import 'question.dart';
import 'schedule.dart';

/// What came out of the tasks that were due.
class TaskReport {
  const TaskReport({this.chatId, this.alert});

  /// The latest new chat.
  final String? chatId;

  /// For a notification. It never says what the task was, as it can show on
  /// the lock screen.
  final String? alert;
}

/// Runs tasks with an [AppState] of their own, so that they don't touch the
/// chat, model or preset the user has open.
class TaskRunner {
  TaskRunner(this._db, {this.onStart});

  final AppDatabase _db;

  /// Called before each task, but not if nothing is due.
  final void Function()? onStart;
  Future<TaskReport>? _work;
  AppState? _state;
  bool _isStopped = false;

  bool get isBusy => _work != null;

  /// Runs what is due, or only [task] and right away. While tasks run, others
  /// wait for the same result.
  Future<TaskReport> run({ScheduledTask? task}) =>
      _work ??= _run(task).whenComplete(() => _work = _state = null);

  /// Leaves the rest of a task, which can be continued in its chat.
  void stop() {
    _isStopped = true;
    _state?.stop();
  }

  Future<TaskReport> _run(ScheduledTask? only) async {
    _isStopped = false;
    final now = DateTime.now();
    final tasks = only != null ? [only] : await _db.tasks();
    String? chatId;
    var done = 0, stopped = 0;
    Question? question;
    for (final task in tasks) {
      if (_isStopped) break;
      final before = await _db.taskRun(task.id);
      final due = only != null ? now : dueTime(task, before, now);
      if (due == null) continue;
      // Another part of the app may just have started it.
      if (only == null && !await _db.claimTask(task.id, due)) continue;
      onStart?.call();
      final state = _state = await AppState.load(_db, isUnattended: true);
      final (chat, error) = await state.runTask(task);
      if (chat == null) {
        // Not run, so it stays due.
        await _db.putTaskRun(
          task.id,
          TaskRun(handled: before?.handled ?? now, error: error),
        );
        continue;
      }
      await _db.putTaskRun(task.id, TaskRun(handled: due));
      chatId = chat.id;
      final last = chat.messages!.last;
      question ??= questionOf(last);
      last.error != null || _isStopped ? stopped++ : done++;
    }
    return TaskReport(
      chatId: chatId,
      alert: question != null
          ? 'A scheduled task has a question'
          : stopped > 0
          ? 'A scheduled task stopped early'
          : done > 1
          ? '$done scheduled tasks are ready'
          : done == 1
          ? 'Your scheduled task is ready'
          : null,
    );
  }
}
