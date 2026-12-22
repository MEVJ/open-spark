import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../api/mcp_client.dart';
import '../data/models.dart';
import '../data/schedule.dart';
import '../data/task_scheduler.dart';
import 'app.dart';
import 'pages.dart';
import 'widgets.dart';

TimeOfDay _time(int minute) =>
    TimeOfDay(hour: minute ~/ 60, minute: minute % 60);

class TasksPage extends StatefulWidget {
  const TasksPage({super.key});

  @override
  State<TasksPage> createState() => _TasksPageState();
}

class _TasksPageState extends State<TasksPage> {
  late final AppLifecycleListener _lifecycle;
  bool _isOnTime = true;

  @override
  void initState() {
    super.initState();
    // The user may come back from Android's settings.
    _lifecycle = AppLifecycleListener(onResume: _check);
    _check();
  }

  Future<void> _check() async {
    final value = await canBeOnTime();
    if (mounted) setState(() => _isOnTime = value);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final text = Theme.of(context).textTheme;
    void open(ScheduledTask? task) =>
        openPage<void>(context, TaskPage(task: task));

    return Scaffold(
      appBar: AppBar(title: const Text('Scheduled tasks')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Section(
            children: [
              for (final task in state.tasks)
                ListTile(
                  leading: Icon(
                    task.isResearch
                        ? Icons.travel_explore_rounded
                        : Icons.schedule_rounded,
                  ),
                  title: Text(
                    task.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    [
                      '${task.daysText} at '
                          '${_time(task.minute).format(context)}',
                      if (state.taskRuns[task.id]?.error case final error?)
                        'It couldn\'t run and will try again. $error',
                    ].join('\n'),
                  ),
                  trailing: Switch(
                    value: task.isOn,
                    onChanged: (on) => state.saveTask(task.turned(on: on)),
                  ),
                  onTap: () => open(task),
                ),
              ListTile(
                leading: const Icon(Icons.add_rounded),
                title: const Text('New task'),
                subtitle: state.tasks.isEmpty
                    ? const Text('Such as a news summary every morning')
                    : null,
                onTap: () => open(null),
              ),
            ],
          ),
          if (!_isOnTime && state.tasks.isNotEmpty)
            Section(
              children: [
                ListTile(
                  leading: const Icon(Icons.alarm_rounded),
                  title: const Text('Run on the minute'),
                  subtitle: const Text(
                    'Android may start tasks later and end long ones early. '
                    'Tap to allow exact times.',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: askToBeOnTime,
                ),
              ],
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              'Each result is a new chat. ${Platform.isAndroid ? 'Tasks also '
                        'run while the app is closed, if your phone can reach '
                        'your server then. ' : 'Tasks run while the app is '
                        'open. '}A missed one runs when you open the app.',
              style: text.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

class TaskPage extends StatefulWidget {
  const TaskPage({super.key, this.task});

  final ScheduledTask? task;

  @override
  State<TaskPage> createState() => _TaskPageState();
}

class _TaskPageState extends State<TaskPage> {
  late final _prompt = TextEditingController(text: widget.task?.prompt);
  late int _minute = widget.task?.minute ?? 7 * 60;
  late Set<int> _days = {...widget.task?.days ?? ScheduledTask.everyDay};
  late String? _presetId = widget.task?.presetId;
  late bool _isResearch = widget.task?.isResearch ?? false;
  late final _allowed = {...?widget.task?.allowed};
  String? _error;

  @override
  void dispose() {
    _prompt.dispose();
    super.dispose();
  }

  /// Null, with a hint on the screen, if something is missing.
  ScheduledTask? _task() {
    if (_prompt.text.trim().isEmpty) {
      setState(() => _error = 'Say what your model should do.');
      return null;
    }
    return ScheduledTask(
      id: widget.task?.id ?? newId(),
      prompt: _prompt.text.trim(),
      minute: _minute,
      days: _days,
      presetId: _presetId,
      isResearch: _isResearch,
      allowed: _allowed,
      isOn: widget.task?.isOn ?? true,
    );
  }

  Future<void> _save() async {
    final task = _task();
    if (task == null) return;
    final state = AppScope.of(context, listen: false);
    Navigator.pop(context);
    await state.saveTask(task);
    await askForNotifications();
  }

  void _runNow() {
    final task = _task();
    if (task == null) return;
    final scheduler = AppScope.schedulerOf(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          scheduler.isBusy
              ? 'Wait until the other task is ready.'
              : 'Running. You get a message when it is ready.',
        ),
      ),
    );
    if (!scheduler.isBusy) scheduler.runNow(task);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final presets = state.presets;
    final preset = presets.where((p) => p.id == _presetId).firstOrNull;
    // Tools that change something need a person each time.
    bool canAllow(ToolServer server, McpTool tool) =>
        !tool.changesThings && server.accessOf(tool) == ToolAccess.ask;
    final asking = [
      for (final server in state.toolServers)
        if (server.tools.any((t) => canAllow(server, t))) server,
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.task == null ? 'New task' : 'Edit task'),
        actions: [
          if (widget.task case final task?)
            IconButton(
              tooltip: 'Delete task',
              icon: const Icon(Icons.delete_outline),
              onPressed: () {
                Navigator.pop(context);
                state.deleteTask(task.id);
              },
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Labeled(
            'What should your model do?',
            child: TextField(
              controller: _prompt,
              minLines: 3,
              maxLines: 8,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: 'Summarize the most important tech news of today',
                hintMaxLines: 3,
                errorText: _error,
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
          ),
          Section(
            title: 'When',
            children: [
              ListTile(
                leading: const Icon(Icons.schedule_rounded),
                title: const Text('Time'),
                trailing: Text(
                  _time(_minute).format(context),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                onTap: () async {
                  final time = await showTimePicker(
                    context: context,
                    initialTime: _time(_minute),
                  );
                  if (time != null && mounted) {
                    setState(() => _minute = time.hour * 60 + time.minute);
                  }
                },
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  spacing: 6,
                  children: [
                    for (final (i, (letter, name)) in const [
                      ('M', 'Monday'),
                      ('T', 'Tuesday'),
                      ('W', 'Wednesday'),
                      ('T', 'Thursday'),
                      ('F', 'Friday'),
                      ('S', 'Saturday'),
                      ('S', 'Sunday'),
                    ].indexed)
                      Expanded(
                        child: _Day(
                          letter: letter,
                          name: name,
                          isChosen: _days.contains(i + 1),
                          onTap: () => setState(() {
                            final days = {..._days};
                            if (!days.remove(i + 1)) days.add(i + 1);
                            // Without a day it would never run.
                            if (days.isNotEmpty) _days = days;
                          }),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          Section(
            title: 'How',
            children: [
              if (presets.isNotEmpty)
                PopupMenuButton<String>(
                  useRootNavigator: true,
                  tooltip: 'Choose a preset',
                  position: PopupMenuPosition.under,
                  initialValue: preset?.id ?? '',
                  onSelected: (id) =>
                      setState(() => _presetId = id.isEmpty ? null : id),
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: '', child: Text('No preset')),
                    for (final p in presets)
                      PopupMenuItem(value: p.id, child: Text(p.name)),
                  ],
                  child: ListTile(
                    leading: const Icon(Icons.tune),
                    title: const Text('Preset'),
                    subtitle: Text(preset?.name ?? 'None'),
                    trailing: const Icon(Icons.expand_more_rounded),
                  ),
                ),
              SwitchListTile(
                secondary: const Icon(Icons.travel_explore_rounded),
                title: const Text('Research'),
                subtitle: Text(
                  state.canResearch
                      ? 'Plans, searches in rounds and writes a report'
                      : 'Needs a web search tool. Connect one in Settings',
                ),
                value: _isResearch && state.canResearch,
                onChanged: state.canResearch
                    ? (value) => setState(() => _isResearch = value)
                    : null,
              ),
              for (final server in asking)
                SwitchListTile(
                  secondary: const Icon(Icons.build_outlined),
                  title: Text('Use ${server.name} without asking'),
                  subtitle: Text(
                    [
                      for (final t in server.tools)
                        if (canAllow(server, t)) t.label,
                    ].join(', '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  value: _allowed.contains(server.id),
                  onChanged: (value) => setState(
                    () => value
                        ? _allowed.add(server.id)
                        : _allowed.remove(server.id),
                  ),
                ),
            ],
          ),
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _runNow,
                  child: const Text('Run now'),
                ),
              ),
              Expanded(
                child: FilledButton(
                  onPressed: _save,
                  child: const Text('Save'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Day extends StatelessWidget {
  const _Day({
    required this.letter,
    required this.name,
    required this.isChosen,
    required this.onTap,
  });

  final String letter;
  final String name;
  final bool isChosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      label: name,
      button: true,
      selected: isChosen,
      excludeSemantics: true,
      child: Material(
        color: isChosen ? colors.primary : colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 42,
            child: Center(
              child: Text(
                letter,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: isChosen ? colors.onPrimary : colors.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
