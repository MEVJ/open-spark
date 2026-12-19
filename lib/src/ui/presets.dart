import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import 'app.dart';
import 'widgets.dart';

void showPresetSheet(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (_) => const _PresetSheet(),
);

class _PresetSheet extends StatelessWidget {
  const _PresetSheet();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);

    void edit(Preset? preset) => Navigator.pushReplacement(
      context,
      MaterialPageRoute<void>(builder: (_) => PresetPage(preset: preset)),
    );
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
                subtitle: preset.instructions.isEmpty
                    ? null
                    : Text(
                        preset.instructions,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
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

class _PresetPageState extends State<PresetPage> {
  late final _name = TextEditingController(text: widget.preset?.name);
  late final _instructions = TextEditingController(
    text: widget.preset?.instructions,
  );
  late double? _temperature = widget.preset?.temperature;
  late bool _pinModel = widget.preset?.selection != null;
  String? _nameError;

  @override
  void dispose() {
    _name.dispose();
    _instructions.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      setState(() => _nameError = 'Give the preset a name.');
      return;
    }
    final state = AppScope.of(context);
    final preset = Preset(
      id: widget.preset?.id ?? newId(),
      name: _name.text.trim(),
      instructions: _instructions.text.trim(),
      temperature: _temperature,
      selection: _pinModel ? widget.preset?.selection ?? state.selection : null,
    );
    Navigator.pop(context);
    await state.savePreset(preset);
    if (widget.preset == null) state.usePreset(preset);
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
          TextButton(onPressed: _save, child: const Text('Save')),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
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
              minLines: 5,
              maxLines: 14,
              decoration: const InputDecoration(
                hintText: 'How should the model behave?',
              ),
            ),
          ),
          const SizedBox(height: 4),
          Section(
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
                subtitle: Text(
                  _temperature?.toStringAsFixed(1) ??
                      "Uses the server's default",
                ),
                value: _temperature != null,
                onChanged: (value) =>
                    setState(() => _temperature = value ? 0.7 : null),
              ),
              if (_temperature case final value?)
                Slider(
                  value: value,
                  max: 2,
                  divisions: 20,
                  label: value.toStringAsFixed(1),
                  onChanged: (v) => setState(() => _temperature = v),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
