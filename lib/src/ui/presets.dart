import 'package:material_ui/material_ui.dart';

import '../api/openai_client.dart';
import '../data/app_state.dart';
import '../data/models.dart';
import '../data/preset_draft.dart';
import 'app.dart';
import 'pages.dart';
import 'widgets.dart';

void showPresetSheet(BuildContext context) => showModalBottomSheet<void>(
  // Over the whole window, menu included.
  useRootNavigator: true,
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (_) => const _PresetSheet(),
);

Text? _summary(Preset preset) =>
    preset.instructions.isEmpty && preset.steps.isEmpty
    ? null
    : Text(
        [
          if (preset.steps.length case final n when n > 0)
            n == 1 ? '1 step' : '$n steps',
          if (preset.instructions.isNotEmpty) preset.instructions,
        ].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );

/// One line for all presets, however many there are.
class PresetTile extends StatelessWidget {
  const PresetTile({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final colors = Theme.of(context).colorScheme;
    final chosen = state.preset;
    if (chosen != null) {
      return ListTile(
        tileColor: colors.primaryContainer,
        textColor: colors.onPrimaryContainer,
        iconColor: colors.onPrimaryContainer,
        leading: const Icon(Icons.tune),
        title: Text(chosen.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: _summary(chosen),
        trailing: IconButton(
          tooltip: 'Use no preset',
          icon: const Icon(Icons.close_rounded),
          onPressed: () => state.usePreset(null),
        ),
        onTap: () => showPresetSheet(context),
      );
    }
    final hasSome = state.presets.isNotEmpty;
    return ListTile(
      leading: const Icon(Icons.tune),
      title: Text(hasSome ? 'Use a preset' : 'Create a preset'),
      subtitle: Text(
        hasSome
            ? state.presets.map((p) => p.name).join(', ')
            : 'Say what you want, and your model writes it',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: hasSome ? const Icon(Icons.chevron_right_rounded) : null,
      onTap: () => hasSome
          ? showPresetSheet(context)
          : openPage<void>(context, const PresetPage()),
    );
  }
}

class _PresetSheet extends StatelessWidget {
  const _PresetSheet();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);

    void edit(Preset? preset) =>
        openPageInstead<void>(context, PresetPage(preset: preset));
    void use(Preset? preset) {
      state.usePreset(preset);
      Navigator.pop(context);
    }

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              leading: const Icon(Icons.chat_bubble_outline),
              title: const Text('No preset'),
              trailing: state.preset == null
                  ? const Icon(Icons.check_rounded)
                  : null,
              onTap: () => use(null),
            ),
            for (final preset in state.presets)
              ListTile(
                leading: const Icon(Icons.tune),
                title: Text(preset.name),
                subtitle: _summary(preset),
                selected: preset.id == state.preset?.id,
                trailing: IconButton(
                  tooltip: 'Edit preset',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => edit(preset),
                ),
                onTap: () => use(preset),
              ),
            ListTile(
              leading: const Icon(Icons.add),
              title: const Text('New preset'),
              onTap: () => edit(null),
            ),
          ],
        ),
      ),
    );
  }
}

class PresetPage extends StatefulWidget {
  const PresetPage({super.key, this.preset});

  final Preset? preset;

  @override
  State<PresetPage> createState() => _PresetPageState();
}

/// The text fields of one step.
class _StepFields {
  _StepFields([PresetStep step = const PresetStep(prompt: '')])
    : title = TextEditingController(text: step.title),
      prompt = TextEditingController(text: step.prompt);

  final TextEditingController title;
  final TextEditingController prompt;

  PresetStep get step =>
      PresetStep(title: title.text.trim(), prompt: prompt.text.trim());

  void dispose() {
    title.dispose();
    prompt.dispose();
  }
}

String _describe(double temperature) => switch (temperature) {
  <= 0.4 => 'precise',
  <= 0.8 => 'balanced',
  _ => 'creative',
};

class _PresetPageState extends State<PresetPage> {
  final _wish = TextEditingController();
  late final _name = TextEditingController(text: widget.preset?.name);
  late final _instructions = TextEditingController(
    text: widget.preset?.instructions,
  );
  late List<_StepFields> _steps = [
    for (final s in widget.preset?.steps ?? const <PresetStep>[])
      _StepFields(s),
  ];
  late double? _temperature = widget.preset?.temperature;
  late bool _pinModel = widget.preset?.selection != null;

  /// A new preset starts with only the wish, to keep the first look simple.
  late bool _showFields = widget.preset != null;
  CancelToken? _writing;

  /// The preset before each change by the model, for the undo button.
  final _undo = <Preset>[];
  String? _wishError;
  String? _nameError;

  @override
  void dispose() {
    _writing?.cancel();
    _wish.dispose();
    _name.dispose();
    _instructions.dispose();
    for (final s in _steps) {
      s.dispose();
    }
    super.dispose();
  }

  Preset _preset() => Preset(
    id: widget.preset?.id ?? newId(),
    name: _name.text.trim(),
    instructions: _instructions.text.trim(),
    steps: [
      for (final s in _steps)
        if (s.step.prompt.isNotEmpty) s.step,
    ],
    temperature: _temperature,
    selection: _pinModel
        ? widget.preset?.selection ??
              AppScope.of(context, listen: false).selection
        : null,
  );

  void _fill(Preset preset) {
    final old = _steps;
    setState(() {
      _showFields = true;
      _nameError = null;
      _name.text = preset.name;
      _instructions.text = preset.instructions;
      _steps = [for (final s in preset.steps) _StepFields(s)];
    });
    // Their text fields are still on screen until the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final s in old) {
        s.dispose();
      }
    });
  }

  Future<void> _write() async {
    final wish = _wish.text.trim();
    if (wish.isEmpty) {
      setState(() => _wishError = 'Describe it in a few words.');
      return;
    }
    FocusScope.of(context).unfocus();
    final before = _preset();
    final hadText = before.instructions.isNotEmpty || before.steps.isNotEmpty;
    final cancel = CancelToken();
    setState(() {
      _writing = cancel;
      _wishError = null;
    });
    try {
      final preset = await AppScope.of(
        context,
        listen: false,
      ).draftPreset(wish, current: hadText ? before : null, cancel: cancel);
      if (!mounted || cancel.isCancelled) return;
      _fill(preset);
      _wish.clear();
      if (hadText) setState(() => _undo.add(before));
    } on ApiException catch (e) {
      if (mounted && !cancel.isCancelled) {
        setState(() => _wishError = e.message);
      }
    } finally {
      if (mounted) setState(() => _writing = null);
    }
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      setState(() => _nameError = 'Give the preset a name.');
      return;
    }
    final state = AppScope.of(context);
    final preset = _preset();
    Navigator.pop(context);
    await state.savePreset(preset);
    if (widget.preset == null) state.usePreset(preset);
  }

  Widget _writer(AppState state) {
    final theme = Theme.of(context);
    final writing = _writing;
    final model = state.selection.model;
    return Labeled(
      _showFields ? 'Change it with your model' : 'What should it do?',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          TextField(
            controller: _wish,
            enabled: writing == null,
            minLines: _showFields ? 1 : 4,
            maxLines: 8,
            decoration: InputDecoration(
              hintText: _showFields
                  ? 'Add a step that checks the facts'
                  : 'Turn my notes into a blog post: plan it, write a draft, '
                        'then make it shorter and friendlier',
              hintMaxLines: 4,
              errorText: _wishError,
              errorMaxLines: 4,
            ),
          ),
          FilledButton.icon(
            onPressed: model == null && writing == null
                ? null
                : writing == null
                ? _write
                : writing.cancel,
            icon: writing == null
                ? const Icon(Icons.auto_awesome_outlined, size: 20)
                : SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: theme.colorScheme.onPrimary,
                    ),
                  ),
            label: Text(
              writing != null
                  ? 'Writing… Tap to stop'
                  : _showFields
                  ? 'Change preset'
                  : 'Write preset',
            ),
          ),
          if (_undo.isNotEmpty)
            OutlinedButton.icon(
              onPressed: writing == null
                  ? () => _fill(_undo.removeLast())
                  : null,
              icon: const Icon(Icons.undo_rounded, size: 20),
              label: const Text('Undo change'),
            ),
          if (!_showFields) ...[
            Text(
              model == null
                  ? 'Choose a model first.'
                  : '${state.modelName(state.selection.providerId, model)} '
                        'writes the instructions and steps. You can change '
                        'everything before you save.',
              style: theme.textTheme.bodySmall,
            ),
            TextButton(
              onPressed: () => setState(() => _showFields = true),
              child: const Text('Write it yourself'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _stepCard(int i) {
    final fields = _steps[i];
    void move(int by) => setState(() {
      _steps.removeAt(i);
      _steps.insert(i + by, fields);
    });
    return Padding(
      key: ObjectKey(fields),
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
      child: Column(
        spacing: 8,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Step ${i + 1}',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              IconButton(
                tooltip: 'Move up',
                icon: const Icon(Icons.arrow_upward_rounded, size: 20),
                onPressed: i == 0 ? null : () => move(-1),
              ),
              IconButton(
                tooltip: 'Move down',
                icon: const Icon(Icons.arrow_downward_rounded, size: 20),
                onPressed: i == _steps.length - 1 ? null : () => move(1),
              ),
              IconButton(
                tooltip: 'Delete step',
                icon: const Icon(Icons.delete_outline, size: 20),
                onPressed: () {
                  setState(() => _steps.removeAt(i));
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => fields.dispose(),
                  );
                },
              ),
            ],
          ),
          TextField(
            controller: fields.title,
            decoration: const InputDecoration(hintText: 'Title'),
          ),
          TextField(
            controller: fields.prompt,
            minLines: 2,
            maxLines: 8,
            decoration: const InputDecoration(
              hintText: 'What should the model do in this step?',
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final pinned = widget.preset?.selection ?? state.selection;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.preset == null ? 'New preset' : 'Edit preset'),
        actions: [
          if (widget.preset case final preset?)
            IconButton(
              tooltip: 'Delete preset',
              icon: const Icon(Icons.delete_outline),
              onPressed: () {
                Navigator.pop(context);
                state.deletePreset(preset);
              },
            ),
          if (_showFields)
            TextButton(
              onPressed: _writing == null ? _save : null,
              child: const Text('Save'),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _writer(state),
              if (_showFields) ...[
                const SizedBox(height: 6),
                Labeled(
                  'Name',
                  child: TextField(
                    controller: _name,
                    decoration: InputDecoration(
                      hintText: 'Code reviewer',
                      errorText: _nameError,
                    ),
                  ),
                ),
                Labeled(
                  'Instructions',
                  child: TextField(
                    controller: _instructions,
                    minLines: 4,
                    maxLines: 14,
                    decoration: const InputDecoration(
                      hintText: 'How should the model behave?',
                    ),
                  ),
                ),
                Section(
                  title: 'Steps',
                  children: [
                    for (var i = 0; i < _steps.length; i++) _stepCard(i),
                    ListTile(
                      leading: const Icon(Icons.add_rounded),
                      title: const Text('Add step'),
                      subtitle: const Text(
                        'Steps run one after another with your next message, '
                        'once in each chat',
                      ),
                      enabled: _steps.length < maxPresetSteps,
                      onTap: () => setState(() => _steps.add(_StepFields())),
                    ),
                  ],
                ),
                Section(
                  title: 'Options',
                  children: [
                    SwitchListTile(
                      title: const Text('Use a specific model'),
                      subtitle: Text(
                        pinned.model == null
                            ? 'No model chosen yet'
                            : '${state.modelName(pinned.providerId, pinned.model!)} · ${pinned.effort.label}',
                      ),
                      value: _pinModel,
                      onChanged: pinned.model == null
                          ? null
                          : (value) => setState(() => _pinModel = value),
                    ),
                    SwitchListTile(
                      title: const Text('Set temperature'),
                      subtitle: Text(switch (_temperature) {
                        null => "Uses the server's default",
                        final t => '${t.toStringAsFixed(1)} · ${_describe(t)}',
                      }),
                      value: _temperature != null,
                      onChanged: (value) =>
                          setState(() => _temperature = value ? 0.7 : null),
                    ),
                    if (_temperature case final value?)
                      Slider(
                        value: value,
                        max: maxTemperature,
                        divisions: 12,
                        label: value.toStringAsFixed(1),
                        onChanged: (v) => setState(() => _temperature = v),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
