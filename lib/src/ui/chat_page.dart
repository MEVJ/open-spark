import 'dart:io' show Platform;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/model_card.dart';
import '../data/attachments.dart';
import '../data/models.dart';
import '../data/question.dart';
import '../data/research.dart';
import '../data/shared.dart';
import '../data/voice.dart';
import '../platform.dart';
import 'app.dart';
import 'attachment_view.dart';
import 'context_ring.dart';
import 'history_drawer.dart';
import 'memory_page.dart';
import 'message_view.dart';
import 'model_sheet.dart';
import 'presets.dart';
import 'tool_servers.dart';
import 'widgets.dart';

class ChatPage extends StatefulWidget {
  const ChatPage({super.key});

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _input = TextEditingController();
  late final _focus = FocusNode(onKeyEvent: isDesktop ? _onKey : null);
  var _scroll = ScrollController();
  String? _scrolledChat;

  /// Each chat's list needs its own controller, because the old and new lists
  /// overlap for a moment when switching.
  void _useScrollFor(String? chatId) {
    if (chatId == _scrolledChat) return;
    _scrolledChat = chatId;
    final old = _scroll;
    _scroll = ScrollController();
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  /// The earlier message being rewritten, if any.
  Message? _editing;

  List<Attachment> _attachments = [];

  /// How many files are still being prepared.
  int _preparing = 0;

  @override
  void initState() {
    super.initState();
    listenForShared(_takeShared);
    WidgetsBinding.instance.addPostFrameCallback((_) => _takeShared());
  }

  /// Puts what another app shared into a new chat, for the user to send.
  Future<void> _takeShared() async {
    final shared = await takeShared();
    if (shared == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.popUntil(context, (route) => route.isFirst);
    AppScope.of(context, listen: false).newChat();
    if (shared.text.isNotEmpty) {
      _input.text = [
        if (_editing == null && _input.text.isNotEmpty) _input.text,
        shared.text,
      ].join('\n\n');
    } else if (_editing != null) {
      _input.clear();
    }
    setState(() => _editing = null);
    if (shared.failed > 0) {
      messenger.showSnackBar(
        const SnackBar(content: Text("Some files couldn't be read.")),
      );
    }
    for (final (file, isPhoto) in shared.files) {
      if (mounted) await _attach(() async => [file], isPhoto: isPhoto);
    }
  }

  Future<void> _attach(
    Future<List<XFile>> Function() pick, {
    bool isPhoto = false,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    void say(String text) =>
        messenger.showSnackBar(SnackBar(content: Text(text)));
    final List<XFile> files;
    try {
      files = await pick();
    } on PlatformException {
      say("The file couldn't be opened.");
      return;
    }
    if (!mounted || files.isEmpty) return;
    setState(() => _preparing += files.length);
    for (final file in files) {
      Attachment? added;
      try {
        added = await readAttachment(file, isPhoto: isPhoto);
      } on AttachmentException catch (e) {
        say(e.message);
      }
      if (!mounted) return;
      setState(() {
        _preparing--;
        if (added != null) _attachments = [..._attachments, added];
      });
    }
  }

  void _showAttachSheet() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheet) {
      Widget option(String label, IconData icon, VoidCallback onTap) =>
          Expanded(
            child: PickTile(
              label: label,
              icon: icon,
              onTap: () {
                Navigator.pop(sheet);
                onTap();
              },
            ),
          );
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              Row(
                spacing: 10,
                children: [
                  if (!isDesktop)
                    option(
                      'Camera',
                      Icons.photo_camera_outlined,
                      () => _attach(takePhoto, isPhoto: true),
                    ),
                  option(
                    'Photos',
                    Icons.photo_outlined,
                    () => _attach(pickPhotos, isPhoto: true),
                  ),
                  option(
                    'Files',
                    Icons.description_outlined,
                    () => _attach(pickDocuments),
                  ),
                ],
              ),
              Section(
                children: [
                  const ResearchTile(),
                  if (AppScope.of(context, listen: false).memory.isOn)
                    const MemoryTile(),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );

  @override
  void dispose() {
    listenForShared(null);
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Enter sends and Shift+Enter starts a new line.
  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    final isEnter =
        event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter;
    if (!isEnter ||
        event is KeyUpEvent ||
        HardwareKeyboard.instance.isShiftPressed ||
        // Enter also confirms a word in Chinese, Japanese and Korean input.
        _input.value.isComposingRangeValid) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent) _send();
    return KeyEventResult.handled;
  }

  void _send([String? suggestion]) {
    final text = suggestion ?? _input.text;
    final state = AppScope.of(context);
    final editing = _editing;
    final attachments = editing?.attachments ?? _attachments;
    if (state.isBusy || _preparing > 0) return;
    if (text.trim().isEmpty && attachments.isEmpty) return;
    // Words that are still being recognised would end up in the next message.
    voice.cancelListening();
    // Close the phone's keyboard to make room for the reply.
    if (!isDesktop) _focus.unfocus();
    _cancelEdit();
    if (editing == null) _attachments = [];
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (editing == null) {
      state.send(text, attachments: attachments);
    } else {
      state.editAndResend(editing, text);
    }
  }

  void _startEdit(Message message) {
    setState(() => _editing = message);
    _input.text = message.text;
    _focus.requestFocus();
  }

  void _cancelEdit() {
    setState(() => _editing = null);
    _input.clear();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final chat = state.current;
    final messages = chat?.messages ?? const <Message>[];
    _useScrollFor(chat?.id);
    // Opening another chat abandons the edit.
    if (!messages.contains(_editing)) _editing = null;

    // Typing on a phone in landscape leaves room for little more than the
    // message box.
    final screen = MediaQuery.sizeOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final compact =
        !isDesktop &&
        keyboard > 0 &&
        screen.width >= 560 &&
        screen.height - keyboard < 300;

    final page = Scaffold(
      drawer: isDesktop ? null : const HistoryDrawer(),
      appBar: compact
          ? null
          : AppBar(
              titleSpacing: isDesktop ? 20 : null,
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (chat != null)
                    Text(chat.title, overflow: TextOverflow.ellipsis),
                  if (state.project case final project?)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 6,
                      children: [
                        Icon(
                          Icons.folder_outlined,
                          size: 15,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        Flexible(
                          child: Text(
                            project.name,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
              actions: [
                if (chat != null || state.project != null)
                  IconButton(
                    tooltip: 'New chat',
                    icon: const Icon(Icons.add_comment_outlined),
                    onPressed: state.newChat,
                  ),
                const SizedBox(width: 4),
              ],
            ),
      body: SafeArea(
        top: compact,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 800),
            child: LayoutBuilder(
              builder: (context, space) => Column(
                children: [
                  Expanded(
                    child: messages.isEmpty
                        ? _Welcome(
                            onPhoto: () => _attach(pickPhotos, isPhoto: true),
                            onFile: () => _attach(pickDocuments),
                          )
                        : Stack(
                            alignment: Alignment.bottomCenter,
                            children: [
                              // Reversed, so the view stays at the newest text
                              // as it grows unless the reader scrolls away.
                              ListView.builder(
                                key: ValueKey(chat?.id),
                                controller: _scroll,
                                reverse: true,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 8,
                                ),
                                itemCount: messages.length,
                                itemBuilder: (context, i) {
                                  final message =
                                      messages[messages.length - 1 - i];
                                  if (message.step case final step?) {
                                    return isResearch(step)
                                        ? const SizedBox.shrink()
                                        : StepMarker(step, message.text);
                                  }
                                  final asked = message.isUser
                                      ? null
                                      : researchStepOf(
                                          messages,
                                          messages.length - 1 - i,
                                        );
                                  // A step that was stopped needs the button
                                  // to try again.
                                  if (asked != null &&
                                      !isResearchReport(asked) &&
                                      (i > 0 || state.isBusy) &&
                                      message.error == null &&
                                      questionOf(message) == null) {
                                    return ResearchBox(
                                      asked,
                                      message,
                                      key: ObjectKey(message),
                                      isGenerating:
                                          i == 0 && state.isGenerating(chat),
                                    );
                                  }
                                  final view = message.isUser
                                      ? UserMessage(
                                          message,
                                          onEdit: () => _startEdit(message),
                                        )
                                      : AssistantMessage(
                                          message,
                                          key: ObjectKey(message),
                                          isLast: i == 0,
                                          isGenerating:
                                              i == 0 &&
                                              state.isGenerating(chat),
                                          onAnswer: _send,
                                          onType: _focus.requestFocus,
                                        );
                                  final summary = chat?.summary;
                                  if (summary == null ||
                                      messages.length - i != chat!.summarized) {
                                    return view;
                                  }
                                  return Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      view,
                                      StepMarker(
                                        'Compacted: the model works from a '
                                        'summary of the chat above',
                                        summary,
                                      ),
                                    ],
                                  );
                                },
                              ),
                              _JumpToLatest(_scroll),
                            ],
                          ),
                  ),
                  // With the keyboard open in landscape there may be too little
                  // room, so this scrolls and keeps the buttons in view.
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: space.maxHeight),
                    child: SingleChildScrollView(
                      primary: false,
                      reverse: true,
                      child: Column(
                        children: [
                          if (state.toolRequest case final request?)
                            ToolRequestCard(request),
                          if (_editing != null)
                            Padding(
                              padding: const EdgeInsets.only(
                                left: 24,
                                right: 12,
                              ),
                              child: Row(
                                children: [
                                  const Expanded(
                                    child: Text(
                                      'Editing. Later messages are replaced.',
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: _cancelEdit,
                                    child: const Text('Cancel'),
                                  ),
                                ],
                              ),
                            ),
                          _Composer(
                            input: _input,
                            focus: _focus,
                            compact: compact,
                            attachments: _editing?.attachments ?? _attachments,
                            preparing: _preparing,
                            onAttach: _editing == null
                                ? _showAttachSheet
                                : null,
                            onRemove: _editing != null
                                ? null
                                : (a) => setState(
                                    () => _attachments = [
                                      for (final other in _attachments)
                                        if (!identical(other, a)) other,
                                    ],
                                  ),
                            onSend: _send,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (!isDesktop) return page;
    return Material(
      child: Row(
        children: [
          const HistoryDrawer(),
          const VerticalDivider(width: 1),
          Expanded(child: page),
        ],
      ),
    );
  }
}

class _Welcome extends StatelessWidget {
  const _Welcome({required this.onPhoto, required this.onFile});

  final VoidCallback onPhoto;
  final VoidCallback onFile;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: const Alignment(0, 0.4),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Text(
              'What are you working on?',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 20),
            Section(
              children: [
                ListTile(
                  leading: const Icon(Icons.description_outlined),
                  title: const Text('Summarize a document'),
                  subtitle: const Text('PDF, Word or text'),
                  onTap: onFile,
                ),
                ListTile(
                  leading: const Icon(Icons.photo_outlined),
                  title: const Text('Ask about a photo'),
                  subtitle: const Text('Charts, receipts, screenshots'),
                  onTap: onPhoto,
                ),
                const PresetTile(),
                if (AppScope.of(context).canResearch) const ResearchTile(),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Turns the next message into a research.
class ResearchTile extends StatelessWidget {
  const ResearchTile({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final can = state.canResearch;
    return ListTile(
      leading: const Icon(Icons.travel_explore_rounded),
      title: const Text('Research'),
      subtitle: Text(
        can
            ? 'Plans, searches in rounds and writes a report'
            : 'Needs a web search tool. Connect one in Settings',
      ),
      trailing: state.researchNext && can
          ? const Icon(Icons.check_rounded)
          : null,
      enabled: can,
      onTap: () {
        state.setResearch(!state.researchNext);
        // Also closes the menu it was chosen from.
        if (ModalRoute.of(context) is PopupRoute) Navigator.pop(context);
      },
    );
  }
}

class _JumpToLatest extends StatelessWidget {
  const _JumpToLatest(this.scroll);

  final ScrollController scroll;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: scroll,
    builder: (context, _) {
      if (!scroll.hasClients || scroll.offset < 240) {
        return const SizedBox.shrink();
      }
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: IconButton.outlined(
          tooltip: 'Jump to latest',
          style: IconButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.surface,
            side: BorderSide(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
          icon: const Icon(Icons.arrow_downward_rounded),
          onPressed: () => scroll.animateTo(
            0,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          ),
        ),
      );
    },
  );
}

/// Types what the user says. Hidden if the device can't do that offline.
class _DictateButton extends StatelessWidget {
  const _DictateButton(this.input);

  final TextEditingController input;

  void _start(BuildContext context) {
    final messenger = ScaffoldMessenger.of(context);
    final before = input.text.trimRight();
    voice.listen(
      onHeard: (text) {
        final all = before.isEmpty ? text : '$before $text';
        input.value = TextEditingValue(
          text: all,
          selection: TextSelection.collapsed(offset: all.length),
        );
      },
      onError: (error) => messenger.showSnackBar(
        SnackBar(
          content: Text(switch (error) {
            'denied' =>
              "To dictate, allow the microphone for Open Spark in the device's "
                  'settings.',
            'language' =>
              "Offline dictation isn't installed for your language.",
            _ => "Dictation didn't work. Try again.",
          }),
          action: error == 'language' && Platform.isAndroid
              ? SnackBarAction(
                  label: 'Download',
                  onPressed: voice.downloadLanguage,
                )
              : null,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: voice,
    builder: (context, _) {
      if (!voice.canListen) return const SizedBox.shrink();
      return IconButton(
        tooltip: voice.isListening ? 'Stop dictation' : 'Dictate',
        isSelected: voice.isListening,
        icon: const Icon(Icons.mic_none_rounded),
        selectedIcon: Icon(
          Icons.mic_rounded,
          color: Theme.of(context).colorScheme.error,
        ),
        onPressed: voice.isListening
            ? voice.finishListening
            : () => _start(context),
      );
    },
  );
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.input,
    required this.focus,
    required this.compact,
    required this.attachments,
    required this.preparing,
    required this.onAttach,
    required this.onRemove,
    required this.onSend,
  });

  final TextEditingController input;
  final FocusNode focus;

  /// Puts everything in one row.
  final bool compact;
  final List<Attachment> attachments;
  final int preparing;
  final VoidCallback? onAttach;
  final ValueChanged<Attachment>? onRemove;

  /// Sends the typed text, or the given suggestion instead.
  final void Function([String? suggestion]) onSend;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final model = state.selection.model;
    final effort = state.selection.effort;
    final showEffort =
        effort != Effort.auto && state.card.efforts.contains(effort);

    final files = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 2),
      child: Row(
        spacing: 8,
        children: [
          for (final a in attachments)
            AttachmentView(
              a,
              onRemove: onRemove == null ? null : () => onRemove!(a),
            ),
          if (preparing > 0)
            const Padding(
              padding: EdgeInsets.all(24),
              child: SizedBox.square(
                dimension: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
        ],
      ),
    );

    final research = Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 4, 6, 0),
        child: InputChip(
          avatar: Icon(
            Icons.travel_explore_rounded,
            size: 18,
            color: colors.onPrimaryContainer,
          ),
          label: const Text('Research'),
          labelStyle: TextStyle(color: colors.onPrimaryContainer),
          backgroundColor: colors.primaryContainer,
          deleteButtonTooltipMessage: 'No research',
          onDeleted: () => state.setResearch(false),
        ),
      ),
    );

    final suggestions = ListenableBuilder(
      listenable: input,
      builder: (context, _) => input.text.isNotEmpty
          ? const SizedBox.shrink()
          : Wrap(
              spacing: 8,
              children: [
                for (final (label, prompt) in const [
                  ('Summarize', 'Summarize this.'),
                  ('Key points', 'List the key points.'),
                  ('Extract text', 'Write out all the text in this.'),
                ])
                  ActionChip(
                    label: Text(label),
                    onPressed: () => onSend(prompt),
                  ),
              ],
            ),
    );

    final modelButton = TextButton(
      onPressed: () => showModelSheet(context),
      style: TextButton.styleFrom(
        foregroundColor: colors.onSurface,
        padding: const EdgeInsets.symmetric(horizontal: 10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              model == null
                  ? 'Choose model'
                  : state.modelName(state.selection.providerId, model),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (showEffort)
            Text(
              '  ${effort.label}',
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
          const SizedBox(width: 2),
          Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 18,
            color: colors.onSurfaceVariant,
          ),
        ],
      ),
    );

    Widget fieldWith(String hint) => TextField(
      // Keeps the keyboard open when the layout changes.
      key: GlobalObjectKey(focus),
      controller: input,
      focusNode: focus,
      minLines: 1,
      maxLines: compact ? 3 : 7,
      textCapitalization: TextCapitalization.sentences,
      style: theme.textTheme.bodyLarge?.copyWith(height: 1.4),
      decoration: InputDecoration(
        hintText: hint,
        filled: false,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        contentPadding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
      ),
    );
    final field = ListenableBuilder(
      listenable: voice,
      builder: (context, _) => fieldWith(
        voice.isListening
            ? 'Listening…'
            : state.pendingQuestion != null
            ? 'Type your answer'
            : state.researchNext
            ? 'What should be researched?'
            : 'Ask anything',
      ),
    );

    final sendStyle = IconButton.styleFrom(
      backgroundColor: colors.secondary,
      foregroundColor: colors.onSecondary,
      disabledBackgroundColor: colors.surfaceContainerHigh,
      disabledForegroundColor: colors.outline,
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(12, 4, 12, compact ? 6 : 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          if (attachments.isNotEmpty && preparing == 0 && !state.isBusy)
            suggestions,
          Container(
            padding: EdgeInsets.all(compact ? 2 : 6),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: colors.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (state.researchNext && state.canResearch) research,
                if (attachments.isNotEmpty || preparing > 0) files,
                if (!compact) field,
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Add photos or files',
                      icon: const Icon(Icons.add_rounded, size: 24),
                      onPressed: onAttach,
                    ),
                    IconButton(
                      tooltip: 'Presets',
                      icon: Icon(
                        Icons.tune_rounded,
                        color: state.preset == null ? null : colors.primary,
                      ),
                      onPressed: () => showPresetSheet(context),
                    ),
                    const ContextRing(),
                    if (compact) ...[
                      Expanded(child: field),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 170),
                        child: modelButton,
                      ),
                    ] else
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: modelButton,
                        ),
                      ),
                    const SizedBox(width: 2),
                    _DictateButton(input),
                    if (state.isBusy)
                      IconButton(
                        tooltip: 'Stop',
                        style: sendStyle,
                        icon: const Icon(Icons.stop_rounded),
                        onPressed: state.stop,
                      )
                    else
                      ListenableBuilder(
                        listenable: input,
                        builder: (context, _) => IconButton(
                          tooltip: 'Send',
                          style: sendStyle,
                          icon: const Icon(Icons.arrow_upward_rounded),
                          onPressed:
                              preparing > 0 ||
                                  (input.text.trim().isEmpty &&
                                      attachments.isEmpty)
                              ? null
                              : onSend,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
