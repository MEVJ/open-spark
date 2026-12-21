import 'package:material_ui/material_ui.dart';

import '../data/memory.dart';
import '../data/models.dart';
import 'app.dart';
import 'widgets.dart';

/// For the row in the settings.
String memoryStatus(Memory memory) => !memory.isOn
    ? 'Off'
    : memory.isEmpty
    ? 'Tell your models where you live and what you like'
    : [
        if (memory.about.trim().isNotEmpty) memory.about.trim(),
        ...memory.facts,
      ].join(' · ').replaceAll('\n', ' ');

class MemoryPage extends StatefulWidget {
  const MemoryPage({super.key});

  @override
  State<MemoryPage> createState() => _MemoryPageState();
}

class _MemoryPageState extends State<MemoryPage> {
  TextEditingController? _about;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _about ??= TextEditingController(text: AppScope.of(context).memory.about);
  }

  @override
  void dispose() {
    _about?.dispose();
    super.dispose();
  }

  /// Returns the new text, or null if nothing should change.
  Future<String?> _write(String title, String text) {
    final input = TextEditingController(text: text);
    return showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: input,
          autofocus: true,
          maxLength: Memory.maxFact,
          minLines: 1,
          maxLines: 4,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'Prefers trains to cars'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, input.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _forgetAll() async {
    final state = AppScope.of(context, listen: false);
    final isSure = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Forget everything?'),
        content: const Text(
          'This deletes the text about you and all that was remembered. '
          'Your chats stay.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Forget'),
          ),
        ],
      ),
    );
    if (isSure != true) return;
    _about?.clear();
    await state.saveMemory(Memory(isOn: state.memory.isOn));
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final memory = state.memory;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Memory'),
        actions: [
          if (!memory.isEmpty)
            IconButton(
              tooltip: 'Forget everything',
              icon: const Icon(Icons.delete_outline),
              onPressed: _forgetAll,
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Section(
            children: [
              SwitchListTile(
                secondary: const Icon(Icons.psychology_outlined),
                title: const Text('Use memory'),
                subtitle: const Text('In all chats, research and tasks'),
                value: memory.isOn,
                onChanged: (v) => state.saveMemory(memory.copyWith(isOn: v)),
              ),
            ],
          ),
          if (memory.isOn) ...[
            Labeled(
              'About you',
              child: TextField(
                controller: _about,
                minLines: 4,
                maxLines: 10,
                maxLength: Memory.maxAbout,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  hintText:
                      'I live in Singapore. Prices in SGD, metric units and '
                      'short answers, please.',
                  hintMaxLines: 4,
                ),
                // Saved while typing, so there is nothing to forget.
                onChanged: (text) =>
                    state.saveMemory(state.memory.copyWith(about: text)),
              ),
            ),
            Section(
              title: 'Remembered',
              children: [
                for (final fact in memory.facts)
                  ListTile(
                    title: Text(fact),
                    onTap: () async {
                      final text = await _write('Change', fact);
                      if (text == null) return;
                      await state.saveMemory(
                        text.trim().isEmpty
                            ? state.memory.without(fact)
                            : state.memory.withFact(text, replaces: fact),
                      );
                    },
                    trailing: IconButton(
                      tooltip: 'Forget',
                      icon: const Icon(Icons.close_rounded, size: 20),
                      onPressed: () =>
                          state.saveMemory(state.memory.without(fact)),
                    ),
                  ),
                if (memory.isFull)
                  const ListTile(
                    leading: Icon(Icons.info_outline_rounded),
                    title: Text('Memory is full. Forget something first.'),
                  )
                else
                  ListTile(
                    leading: const Icon(Icons.add_rounded),
                    title: const Text('Add'),
                    subtitle: memory.facts.isEmpty
                        ? const Text(
                            'Or tell it in a chat. The app asks before it '
                            'saves anything',
                          )
                        : null,
                    onTap: () async {
                      final text = await _write('Remember', '');
                      if (text == null) return;
                      await state.saveMemory(state.memory.withFact(text));
                    },
                  ),
              ],
            ),
          ],
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              'Saved only on this device. It goes to your model with each '
              'message, and the model may use it in what it sends to your '
              'tools, such as a search.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

/// Turns memory off for one chat.
class MemoryTile extends StatelessWidget {
  const MemoryTile({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return SwitchListTile(
      secondary: const Icon(Icons.psychology_outlined),
      title: const Text('Memory'),
      subtitle: Text(
        state.usesMemory
            ? 'This chat knows what you saved about you'
            : 'This chat knows nothing about you',
      ),
      value: state.usesMemory,
      onChanged: state.setUsesMemory,
    );
  }
}

/// Asks whether to remember something, right below the reply.
class SuggestionRow extends StatelessWidget {
  const SuggestionRow(this.message, this.step, {super.key});

  final Message message;
  final ToolStep step;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final colors = Theme.of(context).colorScheme;
    final suggestion = Suggestion.of(step);
    const small = ButtonStyle(
      visualDensity: VisualDensity.compact,
      padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
    );
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 5),
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Row(
        children: [
          Icon(
            suggestion.isSaved
                ? Icons.check_rounded
                : Icons.psychology_outlined,
            size: 19,
            color: colors.onSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text.rich(
              TextSpan(
                text: suggestion.isSaved
                    ? 'Remembered: '
                    : suggestion.replaces != null
                    ? 'Remember from now on: '
                    : 'Remember: ',
                style: TextStyle(fontSize: 14, color: colors.onSurfaceVariant),
                children: [
                  TextSpan(
                    text: suggestion.fact,
                    style: TextStyle(color: colors.onSurface),
                  ),
                ],
              ),
            ),
          ),
          if (suggestion.isSaved)
            TextButton(
              style: small,
              onPressed: () => state.answerSuggestion(message, step, false),
              child: const Text('Undo'),
            )
          else ...[
            TextButton(
              style: small,
              onPressed: () => state.answerSuggestion(message, step, false),
              child: const Text('No'),
            ),
            TextButton(
              style: small,
              onPressed: () => state.answerSuggestion(message, step, true),
              child: const Text('Save'),
            ),
          ],
        ],
      ),
    );
  }
}
