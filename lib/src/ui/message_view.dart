import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/thinking.dart';
import '../data/memory.dart';
import '../data/models.dart';
import '../data/voice.dart';
import '../data/plain.dart';
import '../data/question.dart';
import '../data/research.dart';
import '../data/sources.dart';
import '../tools/tools.dart';
import 'app.dart';
import 'attachment_view.dart';
import 'copy_button.dart';
import 'link.dart';
import 'markdown_view.dart';
import 'memory_page.dart';
import 'question_card.dart';

class UserMessage extends StatelessWidget {
  const UserMessage(this.message, {super.key, required this.onEdit});

  final Message message;
  final VoidCallback onEdit;

  void _actions(BuildContext context) => showModalBottomSheet<void>(
    // Over the whole window, menu included.
    useRootNavigator: true,
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.copy_rounded),
            title: const Text('Copy'),
            onTap: () {
              Clipboard.setData(ClipboardData(text: message.text));
              Navigator.pop(sheet);
            },
          ),
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text('Edit and resend'),
            onTap: () {
              Navigator.pop(sheet);
              onEdit();
            },
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.circular(18)
        .copyWith(bottomRight: const Radius.circular(6));
    final bubble = Container(
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width * 0.82,
      ),
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        borderRadius: shape,
        child: InkWell(
          borderRadius: shape,
          onTap: () => _actions(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            child: Text(
              message.text,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        spacing: 8,
        children: [
          // Takes the full width, so that everything sits on the right.
          const SizedBox(width: double.infinity),
          if (message.attachments.isNotEmpty)
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final a in message.attachments)
                  AttachmentView(
                    a,
                    photoSize: message.attachments.length == 1 ? 260 : 110,
                    crop: message.attachments.length > 1,
                  ),
              ],
            ),
          if (message.text.isNotEmpty) bubble,
        ],
      ),
    );
  }
}

/// Where a preset's next step begins. Tapping it shows the step's prompt.
class StepMarker extends StatefulWidget {
  const StepMarker(this.title, this.prompt, {super.key});

  final String title;
  final String prompt;

  @override
  State<StepMarker> createState() => _StepMarkerState();
}

class _StepMarkerState extends State<StepMarker> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final grey = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => setState(() => _open = !_open),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              const Divider(height: 9),
              Row(
                spacing: 10,
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: theme.textTheme.labelMedium,
                    ),
                  ),
                  Icon(
                    _open ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                    color: grey,
                  ),
                ],
              ),
              if (_open)
                Text(
                  widget.prompt,
                  style: TextStyle(fontSize: 14, height: 1.5, color: grey),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One step of a research, closed so that the report stands out.
class ResearchBox extends StatelessWidget {
  const ResearchBox(
    this.title,
    this.message, {
    super.key,
    required this.isGenerating,
  });

  final String title;
  final Message message;
  final bool isGenerating;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final answer = splitThinking(message.text).answer;
    final thinking = [
      message.reasoning,
      splitThinking(message.text).thinking,
    ].where((t) => t.isNotEmpty).join('\n\n').trim();
    return _GreyBox(
      icon: Icons.travel_explore_rounded,
      isActive: isGenerating,
      title: title,
      glimpse: !isGenerating
          ? null
          : switch (state.activeTool) {
              final tool? => '$tool…',
              _ when message.tools.isNotEmpty =>
                '${message.tools.length} searches and pages so far',
              _ => 'Thinking…',
            },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (thinking.isNotEmpty)
              ThinkingBox(
                text: thinking,
                isActive: false,
                elapsedMs: message.thinkingMs,
              ),
            if (message.tools.isNotEmpty) ToolsBox(message.tools),
            if (answer.isNotEmpty) SelectionArea(child: MarkdownView(answer)),
          ],
        ),
      ),
    );
  }
}

class AssistantMessage extends StatelessWidget {
  const AssistantMessage(
    this.message, {
    super.key,
    required this.isLast,
    required this.isGenerating,
    required this.onAnswer,
    required this.onType,
  });

  final Message message;

  /// Sends the answer to the model's question.
  final ValueChanged<String> onAnswer;

  /// Lets the person type their own.
  final VoidCallback onType;
  final bool isLast;
  final bool isGenerating;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final colors = Theme.of(context).colorScheme;
    final parts = splitThinking(message.text);
    final answer = splitMemory(parts.answer).answer;
    final split = answerOf(message);
    final question = isGenerating ? null : questionOf(message);
    final thinking = [
      message.reasoning,
      parts.thinking,
    ].where((t) => t.isNotEmpty).join('\n\n').trim();
    final calls = [
      for (final t in message.tools)
        if (t.name != projectFilesStep && t.name != memoryStep) t,
    ];
    final activeTool = isGenerating ? state.activeTool : null;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (thinking.isNotEmpty)
            ThinkingBox(
              text: thinking,
              isActive: isGenerating && answer.isEmpty,
              elapsedMs: message.thinkingMs,
            ),
          for (final step in message.tools)
            if (step.name == projectFilesStep) _FilesUsed(step.result),
          if (calls.isNotEmpty || activeTool != null)
            ToolsBox(calls, active: activeTool),
          if (isGenerating &&
              answer.isEmpty &&
              thinking.isEmpty &&
              activeTool == null &&
              state.toolRequest == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                spacing: 10,
                children: [
                  const _Spinner(),
                  if (state.isCompacting)
                    Expanded(
                      child: Text(
                        'Making room in the chat…',
                        style: TextStyle(
                          fontSize: 14,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          if (split.answer.isNotEmpty)
            SelectionArea(child: MarkdownView(split.answer)),
          if (question != null)
            if (isLast && !state.isBusy)
              QuestionCard(question, onAnswer: onAnswer, onType: onType)
            else
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: SelectableText(
                  question.text,
                  style: Theme.of(context).textTheme.bodyLarge!
                      .copyWith(fontWeight: FontWeight.w600),
                ),
              ),
          if (!isGenerating && answer.isNotEmpty)
            SourcesView(
              message,
              behind: researchBehind(
                state.current?.messages ?? const [],
                message,
              ),
            ),
          if (message.error case final error?)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.errorContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(error, style: TextStyle(color: colors.onErrorContainer)),
                  if (isLast && !state.isBusy && state.stoppedInSteps)
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: colors.onErrorContainer,
                        padding: EdgeInsets.zero,
                      ),
                      onPressed: state.regenerate,
                      child: const Text('Continue from this step'),
                    ),
                ],
              ),
            ),
          if (!isGenerating)
            for (final step in message.tools)
              if (step.name == memoryStep) SuggestionRow(message, step),
          if (!isGenerating)
            Transform.translate(
              // Lines the first icon up with the text above it.
              offset: const Offset(-12, 0),
              child: Row(
                children: [
                  if (answer.isNotEmpty)
                    CopyButton(
                      [
                        question == null
                            ? answer
                            : splitQuestion(answer).answer,
                        ?question?.plain,
                      ].where((t) => t.isNotEmpty).join('\n\n'),
                      tooltip: 'Copy reply',
                    ),
                  if (answer.isNotEmpty)
                    ReadAloudButton(
                      message,
                      [
                        split.answer,
                        ?question?.plain,
                      ].where((t) => t.isNotEmpty).join('\n\n'),
                    ),
                  if (isLast)
                    IconButton(
                      tooltip: 'Try again',
                      icon: Icon(
                        Icons.refresh_rounded,
                        size: 20,
                        color: colors.onSurfaceVariant,
                      ),
                      onPressed: state.isBusy ? null : state.regenerate,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class ReadAloudButton extends StatelessWidget {
  const ReadAloudButton(this.message, this.text, {super.key});

  final Message message;
  final String text;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: voice,
    builder: (context, _) {
      if (!voice.canSpeak) return const SizedBox.shrink();
      final isSpeaking = identical(voice.speaking, message);
      return IconButton(
        tooltip: isSpeaking ? 'Stop reading' : 'Read aloud',
        icon: Icon(
          isSpeaking ? Icons.stop_circle_outlined : Icons.volume_up_outlined,
          size: 20,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        onPressed: () {
          final messenger = ScaffoldMessenger.of(context);
          if (isSpeaking) {
            voice.stopSpeaking();
            return;
          }
          voice.speak(
            message,
            text,
            onError: (error) => messenger.showSnackBar(
              SnackBar(
                content: Text(
                  error == 'voice'
                      ? 'This device has no offline voice for this language. '
                            "You can add one in the device's text-to-speech "
                            'settings.'
                      : "The reply couldn't be read aloud.",
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

/// The model's thinking, in a grey box that stays out of the way.
class ThinkingBox extends StatelessWidget {
  const ThinkingBox({
    super.key,
    required this.text,
    required this.isActive,
    this.elapsedMs,
  });

  final String text;
  final bool isActive;
  final int? elapsedMs;

  @override
  Widget build(BuildContext context) {
    final grey = Theme.of(context).colorScheme.onSurfaceVariant;
    return _GreyBox(
      icon: Icons.lightbulb_outline_rounded,
      isActive: isActive,
      title: isActive
          ? 'Thinking…'
          : switch (elapsedMs) {
              null => 'Thoughts',
              final ms => 'Thought for ${(ms / 1000).ceil()}s',
            },
      // A glimpse of the latest thought while it works.
      glimpse: isActive ? text.trim().split('\n').last : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        child: SelectionArea(
          child: Text(
            text,
            style: TextStyle(fontSize: 14, height: 1.5, color: grey),
          ),
        ),
      ),
    );
  }
}

/// Everything the model did with tools for a reply, in one box like its
/// thinking, so the answer comes first.
class ToolsBox extends StatelessWidget {
  const ToolsBox(this.steps, {super.key, this.active});

  final List<ToolStep> steps;

  /// The tool at work now.
  final String? active;

  @override
  Widget build(BuildContext context) {
    final names = {for (final s in steps) _toolLabel(s.name)}.join(', ');
    return _GreyBox(
      icon: Icons.build_outlined,
      isActive: active != null,
      title: switch (active) {
        final tool? => 'Using $tool…',
        null when steps.length == 1 => 'Used $names',
        null => 'Used $names · ${steps.length} times',
      },
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(children: [for (final s in steps) _ToolStepView(s)]),
      ),
    );
  }
}

String _toolLabel(String name) =>
    builtInTools.where((t) => t.name == name).firstOrNull?.label ?? name;

/// A box that shows only its title until it is tapped.
class _GreyBox extends StatefulWidget {
  const _GreyBox({
    required this.icon,
    required this.title,
    required this.isActive,
    required this.child,
    this.glimpse,
  });

  final IconData icon;
  final String title;
  final bool isActive;
  final Widget child;

  /// One line that shows while the box is closed.
  final String? glimpse;

  @override
  State<_GreyBox> createState() => _GreyBoxState();
}

class _GreyBoxState extends State<_GreyBox> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final grey = colors.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: () => setState(() => _open = !_open),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  spacing: 10,
                  children: [
                    if (widget.isActive)
                      const _Spinner()
                    else
                      Icon(widget.icon, size: 18, color: grey),
                    Expanded(
                      child: Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14, color: grey),
                      ),
                    ),
                    Icon(
                      _open ? Icons.expand_less : Icons.expand_more,
                      size: 20,
                      color: grey,
                    ),
                  ],
                ),
              ),
            ),
            if (_open)
              widget.child
            else if (widget.glimpse case final glimpse?)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                child: Text(
                  glimpse,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: grey),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The web pages behind a reply. Closed at first.
class SourcesView extends StatefulWidget {
  const SourcesView(this.message, {super.key, this.behind});

  final Message message;

  /// The research that a report rests on.
  final List<Message>? behind;

  @override
  State<SourcesView> createState() => _SourcesViewState();
}

class _SourcesViewState extends State<SourcesView> {
  late final _sources = sourcesOf(widget.message, behind: widget.behind);

  /// What the model named without a link.
  late final _listed = answerOf(widget.message).listed;
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final sources = _sources;
    if (sources.isEmpty && _listed.isEmpty) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    final grey = colors.onSurfaceVariant;
    final sites = {for (final s in sources) s.site};
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Material(
        color: colors.surfaceContainerLow,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: colors.outlineVariant),
        ),
        child: Column(
          children: [
            InkWell(
              onTap: () => setState(() => _open = !_open),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  spacing: 10,
                  children: [
                    Icon(Icons.public_rounded, size: 18, color: grey),
                    Text(
                      switch (sources.length) {
                        0 => 'Sources',
                        1 => '1 source',
                        final n => '$n sources',
                      },
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        _open ? '' : sites.join(', '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: grey),
                      ),
                    ),
                    Icon(
                      _open ? Icons.expand_less : Icons.expand_more,
                      size: 20,
                      color: grey,
                    ),
                  ],
                ),
              ),
            ),
            if (_open && sources.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                child: SelectionArea(child: MarkdownView(_listed)),
              ),
            if (_open)
              for (final (i, s) in sources.indexed) ...[
                const Divider(height: 1),
                ListTile(
                  dense: true,
                  leading: Text(
                    '${i + 1}',
                    style: TextStyle(fontSize: 13, color: grey),
                  ),
                  minLeadingWidth: 18,
                  title: Text(
                    s.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: s.title == s.site ? null : Text(s.site),
                  onTap: () => showLink(context, '${s.url}'),
                ),
              ],
          ],
        ),
      ),
    );
  }
}

/// The project files that a reply is based on.
class _FilesUsed extends StatelessWidget {
  const _FilesUsed(this.names);

  final String names;

  @override
  Widget build(BuildContext context) {
    final grey = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      child: Row(
        spacing: 10,
        children: [
          Icon(Icons.folder_outlined, size: 17, color: grey),
          Expanded(
            child: Text(
              'Looked in $names',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14, color: grey),
            ),
          ),
        ],
      ),
    );
  }
}

/// What a tool returned. Tap to see all of it and what was sent.
class _ToolStepView extends StatefulWidget {
  const _ToolStepView(this.step);

  final ToolStep step;

  @override
  State<_ToolStepView> createState() => _ToolStepViewState();
}

class _ToolStepViewState extends State<_ToolStepView> {
  bool _open = false;

  static String _sent(String arguments) {
    try {
      final json = jsonDecode(arguments);
      if (json is Map) {
        if (json.isEmpty) return 'Nothing';
        return [
          for (final (name, value) in plainArguments(json)) '$name: $value',
        ].join('\n');
      }
    } on FormatException {
      // The model wrote something else, which is shown as it is.
    }
    return arguments.isEmpty ? 'Nothing' : arguments;
  }

  @override
  Widget build(BuildContext context) {
    final step = widget.step;
    final grey = Theme.of(context).colorScheme.onSurfaceVariant;
    final style = TextStyle(fontSize: 14, color: grey);
    final label = _toolLabel(step.name);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => _open = !_open),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(Icons.build_outlined, size: 17, color: grey),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _open
                    ? SelectionArea(
                        child: Text(
                          '$label\n\nSent\n${_sent(step.arguments)}\n\n'
                          'Received\n${step.result}',
                          style: style,
                        ),
                      )
                    : Text(
                        '$label: ${step.result}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 18,
    child: CircularProgressIndicator(
      strokeWidth: 2,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}
