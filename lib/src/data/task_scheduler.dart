import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'app_state.dart';
import 'database.dart';
import 'schedule.dart';
import 'task_runner.dart';

const _channel = MethodChannel('open_spark/tasks');
const _background = MethodChannel('open_spark/background');

/// Starts tasks at their time while the app is open. On Android, the system
/// also wakes the app when it is closed. A missed task runs when it opens.
class TaskScheduler {
  TaskScheduler(this._state, AppDatabase db, {required this.onReady}) {
    // Goes on if the user leaves the app meanwhile.
    _runner = TaskRunner(
      db,
      onStart: () {
        if (!Platform.isAndroid || _isHidden) return;
        _background.invokeMethod<void>('start', 'Running a scheduled task…');
      },
    );
    if (Platform.isAndroid) {
      _channel.setMethodCallHandler((call) async {
        switch (call.method) {
          case 'run':
            return _answer(await _run());
          case 'stop':
            _runner.stop();
          case 'open':
            await _openChat();
        }
        return null;
      });
    }
    _lifecycle = AppLifecycleListener(
      onHide: () {
        _isHidden = true;
        // The alarm does it now, as Android stops timers in the background.
        if (Platform.isAndroid) _timer?.cancel();
      },
      onShow: () {
        _isHidden = false;
        runDue();
        _openChat();
      },
    );
    _state.addListener(_plan);
    runDue();
    _openChat();
  }

  final AppState _state;
  late final TaskRunner _runner;

  /// Called with a new chat's id while the app is on the screen.
  final void Function(String chatId, String text) onReady;

  late final AppLifecycleListener _lifecycle;
  Timer? _timer;
  DateTime? _planned;
  bool _isHidden = false;

  bool get isBusy => _runner.isBusy;

  Future<void> runDue() => runNow(null);

  /// Runs [task] now, whatever its time is.
  Future<void> runNow(ScheduledTask? task) async {
    if (task == null && _state.tasks.isEmpty) return;
    final report = await _run(task);
    // The app was left while it ran.
    if (report.alert != null && Platform.isAndroid) {
      await _channel.invokeMethod<void>('alert', _answer(report));
    }
  }

  void stop() => _runner.stop();

  /// Returns what still has to be told in a notification.
  Future<TaskReport> _run([ScheduledTask? task]) async {
    if (_runner.isBusy) {
      // Whoever began it tells about it.
      await _runner.run();
      return const TaskReport();
    }
    var report = const TaskReport();
    try {
      report = await _runner.run(task: task);
    } finally {
      if (Platform.isAndroid && !_state.isBusy) {
        await _background.invokeMethod<void>('end');
      }
      await _state.refreshTasks();
      _planned = null;
      _plan();
    }
    if (report.chatId case final id? when !_isHidden) {
      onReady(id, report.alert!);
      return const TaskReport();
    }
    return report;
  }

  void _plan() {
    if (_runner.isBusy) return;
    final next = nextWake(_state.tasks, _state.taskRuns, DateTime.now());
    if (next == _planned && _planned != null) return;
    _planned = next;
    _timer?.cancel();
    if (next != null && !(_isHidden && Platform.isAndroid)) {
      final wait = next.difference(DateTime.now());
      _timer = Timer(wait.isNegative ? Duration.zero : wait, runDue);
    }
    if (Platform.isAndroid) {
      _channel.invokeMethod<void>('plan', next?.millisecondsSinceEpoch ?? 0);
    }
  }

  /// After a tap on a notification.
  Future<void> _openChat() async {
    if (!Platform.isAndroid) return;
    final id = await _channel.invokeMethod<String>('takeChat');
    if (id != null) await _state.openChatById(id);
  }

  void dispose() {
    _state.removeListener(_plan);
    _timer?.cancel();
    _lifecycle.dispose();
  }
}

/// Whether Android lets tasks start on the minute. Other systems don't ask.
Future<bool> canBeOnTime() async =>
    !Platform.isAndroid ||
    (await _channel.invokeMethod<bool>('canBeOnTime') ?? true);

Future<void> askToBeOnTime() => _channel.invokeMethod<void>('askToBeOnTime');

/// Asks once, as a task is of little use if nothing tells that it is ready.
Future<void> askForNotifications() async {
  if (!Platform.isAndroid) return;
  await _background.invokeMethod<void>('ask');
}

Map<String, Object?> _answer(TaskReport report) => {
  'alert': report.alert,
  'chat': report.chatId,
};

/// Runs what is due without any screen, after Android started the app for it.
Future<void> runTasksInBackground(AppDatabase db) async {
  final runner = TaskRunner(db);
  _channel.setMethodCallHandler((call) async {
    if (call.method == 'stop') runner.stop();
  });
  var report = const TaskReport();
  DateTime? next;
  try {
    report = await runner.run();
    final tasks = await db.tasks();
    next = nextWake(tasks, {
      for (final t in tasks) t.id: ?await db.taskRun(t.id),
    }, DateTime.now());
  } finally {
    await _channel.invokeMethod<void>('done', {
      ..._answer(report),
      'next': next?.millisecondsSinceEpoch ?? 0,
    });
  }
}
