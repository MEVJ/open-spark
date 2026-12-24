import 'dart:async';
import 'dart:convert';
import 'dart:ffi' hide Size;
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_spark/main.dart' as app;
import 'package:open_spark/src/data/attachments.dart';
import 'package:open_spark/src/data/memory.dart';
import 'package:open_spark/src/data/models.dart';
import 'package:open_spark/src/data/voice.dart';
import 'package:open_spark/src/platform.dart';
import 'package:open_spark/src/ui/app.dart';
import 'package:open_spark/src/ui/backup_page.dart';
import 'package:open_spark/src/ui/cards.dart';
import 'package:open_spark/src/ui/markdown_view.dart';
import 'package:open_spark/src/ui/memory_page.dart';
import 'package:open_spark/src/ui/presets.dart';
import 'package:open_spark/src/ui/question_card.dart';
import 'package:open_spark/src/ui/project_page.dart';
import 'package:open_spark/src/ui/settings_page.dart';

/// Runs the real app against a stand-in model server. It needs an app without
/// saved servers. On phones it removes the app and its data when it ends.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('attachments', () {
    test('shrinks a photo and puts it on white', () async {
      final file = await _write('photo.png', await _png(2000, 1000));
      final photo = await readAttachment(file, isPhoto: true);
      final image = await _decode(photo.images.single);
      expect((image.width, image.height), (1536, 768));
      expect(await _isRed(image, 0.25, 0.5), isTrue);
      expect(await _isWhite(image, 0.75, 0.5), isTrue);
      expect(
        File(file.path).existsSync(),
        isDesktop,
        reason: 'phones delete their copy, computers keep the original',
      );
    });

    test('does not enlarge a small photo', () async {
      final file = await _write('small.png', await _png(100, 50));
      final photo = await readAttachment(file, isPhoto: true);
      final image = await _decode(photo.images.single);
      expect((image.width, image.height), (100, 50));
    });

    test('turns PDF pages into images the right way up', () async {
      final pdf = await readAttachment(await _write('two.pdf', _pdf()));
      expect(pdf.pageCount, 2);
      final upright = await _decode(pdf.images[0]);
      // Some PDF readers round the short side up.
      expect(upright.width, closeTo(768, 1));
      expect(upright.height, 1536);
      expect(await _isRed(upright, 0.5, 0.25), isTrue);
      expect(await _isWhite(upright, 0.5, 0.75), isTrue);
      final sideways = await _decode(pdf.images[1]);
      expect(sideways.width, 1536);
      expect(sideways.height, closeTo(768, 1));
      expect(await _isRed(sideways, 0.75, 0.5), isTrue);
      expect(await _isWhite(sideways, 0.25, 0.5), isTrue);
    });

    test('explains a damaged file', () async {
      for (final name in ['bad.pdf', 'bad.png', 'bad.docx']) {
        final file = await _write(name, utf8.encode('not really'));
        await expectLater(
          readAttachment(file),
          throwsA(isA<AttachmentException>()),
          reason: name,
        );
      }
    });
  });

  testWidgets('connects, chats and switches chats', (tester) async {
    final requests = <Map<String, Object?>>[];
    final toolCalls = <Object?>[];
    final server = await _startServer(requests, toolCalls);
    addTearDown(() => server.close(force: true));

    await app.main();
    await _waitFor(tester, find.text('Connect your model'));
    await tester.enterText(
      find.byType(EditableText).first,
      'http://127.0.0.1:${server.port}',
    );
    await tester.enterText(find.byType(EditableText).at(1), 'test-key');
    // A phone keyboard may cover the button, so scroll to it.
    await _hold(tester, const Duration(seconds: 1));
    await tester.ensureVisible(find.text('Connect'));
    await tester.pump();
    await _screenshot(tester, 'start');
    await tester.tap(find.text('Connect'));
    await _waitFor(tester, find.text('What are you working on?'));
    await _screenshot(tester, 'welcome');

    Future<void> send(String text) async {
      // On computers the menu's search box comes first.
      await tester.enterText(find.byType(EditableText).last, text);
      await tester.pump();
      if (isDesktop) {
        final sent = requests.length;
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
        await _hold(tester, const Duration(milliseconds: 500));
        expect(requests.length, sent, reason: 'Shift+Enter does not send');
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      } else {
        await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
      }
      await _waitFor(
        tester,
        find.textContaining('You said: $text', findRichText: true),
      );
    }

    await send('first question');
    await _hold(tester);

    final state = tester.widget<ChatApp>(find.byType(ChatApp)).state;
    // The title bar on Linux follows the app.
    if (Platform.isLinux) {
      for (final mode in [ThemeMode.dark, ThemeMode.light, ThemeMode.dark]) {
        state.setThemeMode(mode);
        await _hold(tester, const Duration(seconds: 1));
        final isDark = _gtkIsDark();
        debugPrint('Title bar for ${mode.name}: dark = $isDark');
        expect(isDark, mode == ThemeMode.dark, reason: mode.name);
      }
      state.setThemeMode(ThemeMode.system);
      await _hold(tester, const Duration(seconds: 1));
    }
    state.newChat();
    await _waitFor(tester, find.text('What are you working on?'));
    final photo = await readAttachment(
      await _write('photo.png', await _png(800, 400)),
      isPhoto: true,
    );
    await state.send('second question', attachments: [photo]);
    await _waitFor(
      tester,
      find.textContaining('You said: second question', findRichText: true),
    );
    expect(jsonEncode(requests.last), contains('data:image/jpeg;base64,'));
    await _hold(tester);
    await _screenshot(tester, 'photo');

    if (!isDesktop) {
      await tester.tap(find.byIcon(Icons.menu));
    }
    await _waitFor(tester, find.text('Settings'));
    await _hold(tester);
    await tester.tap(find.text('first question').last);
    await _waitFor(
      tester,
      find.textContaining('You said: first question', findRichText: true),
    );
    expect(find.text('Settings'), isDesktop ? findsOneWidget : findsNothing);
    expect(tester.takeException(), isNull);
    await _hold(tester);
    await _screenshot(tester, 'chat');

    // Finds the tools, which are off, turns one on and approves a request.
    expect(requests.any((r) => r.containsKey('tools')), isFalse);
    if (!isDesktop) {
      await tester.tap(find.byIcon(Icons.menu));
      await _waitFor(tester, find.text('Settings'));
    }
    await tester.tap(find.text('Settings'));
    await _waitFor(tester, find.byType(SettingsPage));
    await tester.scrollUntilVisible(
      find.text('Add tool server'),
      150,
      scrollable: find
          .descendant(
            of: find.byType(SettingsPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await _hold(tester, const Duration(seconds: 1));
    await tester.tap(find.text('Add tool server'));
    await _waitFor(tester, find.text('Demo tools'));
    await _screenshot(tester, 'tools-found');
    await tester.tap(find.text('Demo tools'));
    await _waitFor(tester, find.text('Look up'));
    expect(state.toolServers.single.toolsOn, 0);
    await _screenshot(tester, 'tools');
    await tester.tap(find.text('Off').last);
    await _waitFor(tester, find.text('Ask first'));
    await tester.tap(find.text('Ask first').last);
    await _hold(tester, const Duration(seconds: 1));
    expect(state.toolServers.single.toolsOn, 1);
    // Changing the connection leads back to the tools, and Done to settings.
    await tester.tap(find.text('Address and key'));
    await _waitFor(tester, find.text('Connect'));
    await tester.tap(find.text('Connect'));
    await _waitFor(tester, find.text('Done'));
    expect(state.toolServers.single.toolsOn, 1);
    await tester.tap(find.text('Done'));
    await _waitFor(tester, find.byType(SettingsPage));
    await tester.pageBack();
    await _hold(tester, const Duration(seconds: 1));
    // The settings took the focus away.
    await tester.tap(find.byType(EditableText).last);
    await _hold(tester, const Duration(seconds: 1));
    await tester.enterText(find.byType(EditableText).last, 'use the tool');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
    await _waitFor(tester, find.text('Allow Look up?'));
    expect(toolCalls, isEmpty, reason: 'nothing is sent before the answer');
    expect(find.textContaining('Query\ncats', findRichText: true), findsOne);
    await _hold(tester);
    await _screenshot(tester, 'tool-request');
    // The stand-in model uses the tool twice, but this is asked only once.
    await tester.tap(find.text('This reply'));
    await _waitFor(
      tester,
      find.textContaining('You said: found cats', findRichText: true),
    );
    expect(toolCalls, [
      {'query': 'cats'},
      {'query': 'cats'},
    ]);
    expect(tester.takeException(), isNull);
    await _hold(tester);
    await _screenshot(tester, 'tool-answer');
    // What the tool did stays closed until it is tapped.
    expect(find.textContaining('Look up: found'), findsNothing);
    await tester.ensureVisible(find.text('Used Look up · 2 times'));
    await tester.tap(find.text('Used Look up · 2 times'));
    await _waitFor(tester, find.textContaining('Look up: found'));
    await tester.tap(find.text('Used Look up · 2 times'));
    await _hold(tester, const Duration(seconds: 1));
    await tester.ensureVisible(find.text('1 source'));
    await _hold(tester, const Duration(seconds: 1));
    await tester.tap(find.text('1 source'));
    await _waitFor(tester, find.text('A page about cats'));
    await _screenshot(tester, 'sources');

    // Research plans, searches for each question and reports.
    state.newChat();
    await _hold(tester, const Duration(seconds: 1));
    await tester.tap(find.byTooltip('Add photos or files'));
    await _waitFor(tester, find.text('Files'));
    await _screenshot(tester, 'add-menu');
    await tester.tap(find.text('Research').last);
    await _hold(tester, const Duration(seconds: 1));
    expect(state.researchNext, isTrue);
    expect(find.text('What should be researched?'), findsOne);
    await _screenshot(tester, 'research-ready');
    unawaited(state.send('cats or dogs'));
    await _waitFor(tester, find.text('Allow Look up?'));
    await tester.tap(find.text('This reply'));
    await _waitFor(tester, find.textContaining('Cats win', findRichText: true));
    await _hold(tester);
    expect(state.isBusy, isFalse);
    expect(state.researchNext, isFalse);
    expect(find.text('Research: Plan'), findsOne);
    expect(find.text('Research 1 of 2: Are cats calm?'), findsOne);
    expect(find.text('Research 2 of 2: Are dogs loud?'), findsOne);
    expect(find.text('Research: Report'), findsNothing);
    expect(find.text('1 source'), findsOne);
    expect(
      find.textContaining('You said: found cats', findRichText: true),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
    await _screenshot(tester, 'research');
    await tester.tap(find.text('Research 1 of 2: Are cats calm?'));
    await _hold(tester, const Duration(seconds: 1));
    expect(
      find.textContaining('You said: found cats', findRichText: true),
      findsOne,
    );
    await _screenshot(tester, 'research-step');

    // Stopped in the middle, it goes on from there.
    state
      ..newChat()
      ..setResearch(true);
    unawaited(state.send('birds or fish'));
    await _waitFor(tester, find.text('Allow Look up?'));
    state.stop();
    await _waitFor(tester, find.byTooltip('Try again'));
    expect(state.isBusy, isFalse);
    expect(state.stoppedInSteps, isTrue);
    await tester.tap(find.byTooltip('Try again'));
    await _waitFor(tester, find.text('Allow Look up?'));
    await tester.tap(find.text('This reply'));
    await _waitFor(tester, find.textContaining('Cats win', findRichText: true));
    await _hold(tester);
    expect(find.text('Research: Plan'), findsOne);
    expect(find.text('Research 2 of 2: Are dogs loud?'), findsOne);

    // A scheduled task runs beside the open chat.
    final open = state.current;
    if (!isDesktop) {
      await tester.tap(find.byTooltip('Open navigation menu'));
      await _waitFor(tester, find.text('Scheduled tasks'));
    }
    await tester.tap(find.text('Scheduled tasks'));
    await _waitFor(tester, find.text('New task'));
    await tester.tap(find.text('New task'));
    await _waitFor(tester, find.text('Run now'));
    await tester.enterText(find.byType(EditableText).last, 'Morning news');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.tap(find.bySemanticsLabel('Sunday'));
    await _hold(tester);
    await _screenshot(tester, 'task');
    await tester.scrollUntilVisible(
      find.text('Save'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Save'));
    // Only in the list, unlike the name. Some systems show 07:00.
    await _waitFor(
      tester,
      find.textContaining(RegExp('Mon, Tue, Wed, Thu, Fri, Sat at 0?7:00')),
    );
    await _screenshot(tester, 'tasks');
    // As if its time had come while the app was closed.
    final task = state.tasks.single;
    unawaited(
      AppScope.schedulerOf(tester.element(find.text('New task'))).runNow(task),
    );
    await _waitFor(tester, find.text('Your scheduled task is ready'));
    expect(state.current, same(open));
    expect(
      '${requests.last['messages']}',
      contains('This is a scheduled task.'),
    );
    // Its tools are set to ask, and nobody could answer.
    expect(requests.last['tools'], isNull);
    await tester.tap(find.text('Open'));
    await _waitFor(
      tester,
      find.textContaining('You said: Morning news', findRichText: true),
    );
    expect(state.current!.title, startsWith('Morning news · '));
    await _screenshot(tester, 'task-result');
    await state.deleteTask(task.id);

    // A tool that changes something asks each time, whatever was chosen.
    final toolbox = state.toolServers.single;
    final [delete, lookUp] = toolbox.tools;
    await state.setToolAccess(toolbox.id, ToolAccess.off, lookUp);
    await state.setToolAccess(toolbox.id, ToolAccess.always, delete);
    state.newChat();
    unawaited(state.send('use the tool'));
    for (var i = 0; i < 2; i++) {
      await _waitFor(tester, find.text('Allow Delete page?'));
      expect(find.text('This reply'), findsNothing);
      if (i == 0) await _screenshot(tester, 'change');
      await tester.tap(find.text('Allow once'));
      await _hold(tester, const Duration(milliseconds: 300));
    }
    await _waitFor(tester, find.text('Used Delete page · 2 times'));
    await state.setToolAccess(toolbox.id, ToolAccess.off, delete);
    await state.setToolAccess(toolbox.id, ToolAccess.ask, lookUp);

    // A model that never stops asking for tools still has to answer.
    state.newChat();
    unawaited(state.send('never stop'));
    await _waitFor(tester, find.text('Allow Look up?'));
    await tester.tap(find.text('This reply'));
    await _waitFor(
      tester,
      find.textContaining('You have used all tool calls', findRichText: true),
    );
    expect(find.text('Used Look up · 12 times'), findsOne);
    expect(find.textContaining('tool_call>', findRichText: true), findsNothing);
    expect(state.isBusy, isFalse);

    // Models sometimes forget the code block around a chart, or a word in it.
    state.newChat();
    await state.send(
      '\n\nchart: {"type":"bar","title":"Rating","unit":"/5","labels":'
      '["Twelve Data","Finnhub","Massive"],"series":['
      '{"name":"Quality":[4.5,3.5,4.5]},{"name":"Value":[4.5,4,3]}]}\n\nDone.',
    );
    await _hold(tester);
    expect(find.byType(DataCard), findsOne);
    expect(tester.takeException(), isNull);

    // One that can't be drawn shows no data until it is tapped.
    state.newChat();
    await state.send('A\n\n```chart\n{"type":"bar","title":"Lost"}\n```');
    await _hold(tester, const Duration(seconds: 2));
    expect(find.textContaining('made a mistake in this chart'), findsOne);
    expect(find.byType(CodeBlock), findsNothing);
    expect(tester.takeException(), isNull);

    // A list of sources that the model wrote belongs in the closed box.
    state.newChat();
    await state.send(
      'Buy A.\n\n---\n\n## Sources\n\n'
      '- Shop A, prices: https://shop.example/a\n'
      '- Shop B: https://shop.example/b',
    );
    await _hold(tester);
    expect(find.text('2 sources'), findsOne);
    expect(
      find.descendant(
        of: find.byType(MarkdownView),
        matching: find.textContaining('shop.example', findRichText: true),
      ),
      findsNothing,
    );
    await _screenshot(tester, 'written_sources');

    // Draws charts and the weather, also when the numbers are shown.
    state.newChat();
    await _hold(tester, const Duration(seconds: 1));
    await state.send(_cards);
    await _waitFor(tester, find.byType(DataCard));
    expect(tester.takeException(), isNull);
    final list = find
        .ancestor(
          of: find.byType(DataCard).first,
          matching: find.byType(Scrollable),
        )
        .first;
    for (final title in ['Price', 'Sales', 'Share', 'Singapore']) {
      await tester.scrollUntilVisible(
        find.descendant(of: find.byType(DataCard), matching: find.text(title)),
        // The newest message is at the bottom, where the list starts.
        title == 'Price' ? -200 : 200,
        scrollable: list,
      );
      await _hold(tester);
      expect(tester.takeException(), isNull, reason: title);
      await _screenshot(tester, 'card-$title');
    }
    await tester.scrollUntilVisible(
      find.byTooltip('Show numbers').first,
      -200,
      scrollable: list,
    );
    await tester.ensureVisible(find.byTooltip('Show numbers').first);
    await _hold(tester, const Duration(seconds: 1));
    await tester.tap(find.byTooltip('Show numbers').first);
    await _waitFor(tester, find.byTooltip('Show chart'));
    expect(tester.takeException(), isNull);
    await _screenshot(tester, 'card-numbers');

    // A pinned chat moves to the top and survives a restart.
    final pinned = state.chats.last;
    await state.pinChat(pinned, true);
    if (!isDesktop) await tester.tap(find.byIcon(Icons.menu));
    await _waitFor(tester, find.text('Pinned'));
    await _hold(tester);
    await _screenshot(tester, 'pinned');
    expect(await state.exportChat(pinned), contains('## You'));
    if (!isDesktop) {
      await tester.tapAt(
        tester.getBottomRight(find.byType(ChatApp)) - const Offset(8, 200),
      );
      await _hold(tester, const Duration(seconds: 1));
    }

    // The model writes a preset with steps, which then run one after another.
    state.newChat();
    await _hold(tester, const Duration(seconds: 1));
    await tester.tap(find.byTooltip('Presets'));
    await _waitFor(tester, find.text('New preset'));
    await tester.tap(find.text('New preset'));
    await _waitFor(tester, find.text('Write preset'));
    await _screenshot(tester, 'preset-wish');
    await tester.enterText(find.byType(EditableText).last, 'a blog post');
    await tester.tap(find.text('Write preset'));
    await _waitFor(tester, find.text('Change preset'));
    expect(find.text('Blog writer'), findsOne);
    expect(find.text('Step 2'), findsOne);
    expect(tester.takeException(), isNull);
    await _hold(tester);
    await _screenshot(tester, 'preset-draft');
    // A change by the model can be undone on the page, without a banner.
    final presetFields = find.descendant(
      of: find.byType(PresetPage),
      matching: find.byType(EditableText),
    );
    expect(find.text('Undo change'), findsNothing);
    await tester.enterText(presetFields.at(1), 'My writer');
    await tester.enterText(presetFields.first, 'call it something else');
    await tester.ensureVisible(find.text('Change preset'));
    await tester.tap(find.text('Change preset'));
    await _waitFor(tester, find.text('Undo change'));
    await _hold(tester, const Duration(seconds: 1));
    expect(find.text('Blog writer'), findsOne);
    expect(find.byType(SnackBar), findsNothing);
    await tester.ensureVisible(find.text('Undo change'));
    await tester.tap(find.text('Undo change'));
    await _hold(tester, const Duration(seconds: 1));
    expect(find.text('My writer'), findsOne);
    expect(find.text('Undo change'), findsNothing);
    await tester.enterText(presetFields.at(1), 'Blog writer');
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Save'));
    await _hold(tester, const Duration(seconds: 1));
    expect(state.preset?.steps, hasLength(2));
    final asked = requests.length;
    await state.send('my notes');
    await _hold(tester);
    expect(find.text('Step 2 of 2: Shorten'), findsOne);
    expect(state.isBusy, isFalse);
    expect(requests.length - asked, 2);
    expect(
      [for (final m in requests.last['messages']! as List) (m as Map)['role']]
          .skipWhile((role) => role == 'system'),
      ['user', 'assistant', 'user'],
    );
    expect(tester.takeException(), isNull);
    await _screenshot(tester, 'preset-steps');
    await state.send('thanks');
    expect(requests.length - asked, 3, reason: 'steps run once in a chat');
    state.newChat();
    expect(state.preset, isNull, reason: 'a preset stays in its chat');

    // A step can ask, and goes on with the answer.
    await state.savePreset(
      const Preset(
        id: 'buy',
        name: 'Buy well',
        steps: [
          PresetStep(title: 'Needs', prompt: 'Ask first.'),
          PresetStep(title: 'Advice', prompt: 'Recommend one.'),
        ],
      ),
    );
    await _hold(tester, const Duration(seconds: 1));
    expect(find.text('Blog writer, Buy well'), findsOne);
    await _screenshot(tester, 'welcome-presets');
    await tester.tap(find.text('Use a preset'));
    await _waitFor(tester, find.text('No preset'));
    await tester.tap(find.text('Buy well'));
    await _hold(tester, const Duration(seconds: 1));
    expect(state.preset?.id, 'buy');
    await tester.tap(find.byTooltip('Use no preset'));
    await _hold(tester, const Duration(seconds: 1));
    expect(state.preset, isNull);
    state.usePreset(state.presets.firstWhere((p) => p.id == 'buy'));
    await _hold(tester, const Duration(seconds: 2));
    await state.send('a phone');
    await _hold(tester);
    expect(find.byType(QuestionCard), findsOne);
    expect(find.text('Type your answer'), findsOne);
    expect(find.textContaining('Step 2 of 2'), findsNothing);
    expect(state.isBusy, isFalse);
    expect(tester.takeException(), isNull);
    await _screenshot(tester, 'question');
    await tester.tap(find.text('Best condition'));
    await _waitFor(tester, find.text('Step 2 of 2: Advice'));
    await _hold(tester);
    expect(find.byType(QuestionCard), findsNothing);
    expect(state.isBusy, isFalse);
    await tester.drag(
      find.byWidgetPredicate((w) => w is ListView && w.reverse),
      const Offset(0, 300),
    );
    await _hold(tester, const Duration(seconds: 1));
    expect(find.text('What matters most to you?'), findsOne);
    expect(
      '${requests[requests.length - 2]['messages']}',
      contains('Best condition\n\nThis answers your question.'),
    );

    // The same in a chat, with an answer of one's own.
    state.newChat();
    await state.send('Ask first.');
    await _hold(tester);
    await tester.tap(find.text('Type something else…'));
    await _hold(tester, const Duration(seconds: 1));
    tester.testTextInput.enterText('A small one');
    await _hold(tester, const Duration(seconds: 1));
    await tester.tap(find.byTooltip('Send'));
    await _waitFor(
      tester,
      find.textContaining('You said: A small one', findRichText: true),
    );
    expect(find.byType(QuestionCard), findsNothing);
    state.newChat();

    // The model works from a summary once the chat is compacted.
    String given() => [
      for (final m in requests.last['messages']! as List)
        if ((m as Map)['role'] != 'system') m['content'],
    ].join('|');
    await state.send('my cat is called Miso');
    await _hold(tester, const Duration(seconds: 1));
    await tester.tap(find.byTooltip('Context: 0% used'));
    await _waitFor(tester, find.text('Compact now'));
    await _screenshot(tester, 'context');
    await tester.tap(find.text('Compact now'));
    await _waitFor(tester, find.textContaining('Compacted:'));
    // It is shown a moment before it is saved.
    while (state.isBusy) {
      await _hold(tester, const Duration(milliseconds: 100));
    }
    expect(given(), contains('Miso'));
    expect(given(), contains('Summarize this chat'));
    await state.send('hello again');
    expect(given(), startsWith('Summary of the earlier part of this chat:'));
    expect(given(), isNot(contains('Miso')));

    // At 90% it happens by itself. The stand-in model repeats the text.
    await state.send('long ' * 12000);
    expect(state.contextShare, greaterThan(0.9));
    final before = requests.length;
    await state.send('and now?');
    expect(requests.length - before, 2);
    expect(given().length, lessThan(5000));
    expect(given(), endsWith('and now?'));
    expect(state.contextShare, lessThan(0.1));
    await _hold(tester, const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
    state.newChat();

    // What the person saves about themselves reaches every chat.
    String told() => '${(requests.last['messages']! as List).first}';
    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    navigator.push(MaterialPageRoute<void>(builder: (_) => const MemoryPage()));
    await _waitFor(tester, find.text('Use memory'));
    await tester.enterText(
      find.descendant(
        of: find.byType(MemoryPage),
        matching: find.byType(EditableText),
      ),
      'I live in Singapore.',
    );
    await _hold(tester, const Duration(seconds: 1));
    await tester.ensureVisible(find.text('Add'));
    await tester.tap(find.text('Add'));
    await _waitFor(tester, find.text('Remember'));
    await tester.enterText(find.byType(EditableText).last, 'Likes trains.');
    await tester.tap(find.text('Save'));
    await _hold(tester, const Duration(seconds: 1));
    expect(find.text('Likes trains'), findsOne);
    navigator.pop();
    await _hold(tester, const Duration(seconds: 1));

    // The model suggests, and only a tap saves.
    await state.send('I have a cat. Suggest something.');
    await _hold(tester);
    expect(told(), contains('I live in Singapore.\n- Likes trains'));
    expect(state.current!.messages!.last.text, 'Lovely!');
    expect(find.textContaining('facts'), findsNothing);
    expect(state.memory.facts, ['Likes trains']);
    await _screenshot(tester, 'memory-ask');
    await tester.tap(find.text('Save'));
    await _hold(tester, const Duration(seconds: 1));
    expect(state.memory.facts, ['Likes trains', 'Has a cat']);
    await tester.tap(find.text('Undo'));
    await _hold(tester, const Duration(seconds: 1));
    expect(state.memory.facts, ['Likes trains']);
    expect(find.byType(SuggestionRow), findsNothing);
    // A no counts for other chats too.
    state.newChat();
    await state.send('I have a cat. Suggest something.');
    await _hold(tester, const Duration(seconds: 1));
    expect(find.byType(SuggestionRow), findsNothing);
    // Asking for it is enough.
    state.newChat();
    await state.send('Remember that I have a bike. Suggest something.');
    await _hold(tester, const Duration(seconds: 1));
    expect(state.memory.facts, ['Likes trains', 'Has a bike']);
    expect(find.text('Undo'), findsOne);
    // But not if a file could have put it there.
    state.newChat();
    await state.send(
      'Remember this. I have a boat. Suggest something.',
      attachments: [Attachment.text('a.txt', 'Has a boat')],
    );
    await _hold(tester, const Duration(seconds: 1));
    expect(state.memory.facts, ['Likes trains', 'Has a bike']);
    expect(find.text('Save'), findsOne);

    // A chat can do without.
    state.newChat();
    await _hold(tester, const Duration(seconds: 1));
    await tester.tap(find.byTooltip('Add photos or files'));
    await _waitFor(tester, find.byType(MemoryTile));
    await _hold(tester, const Duration(seconds: 1));
    await tester.tap(find.byType(MemoryTile));
    await _hold(tester, const Duration(seconds: 1));
    expect(state.usesMemory, isFalse);
    expect(find.text('This chat knows nothing about you'), findsOne);
    await tester.tapAt(const Offset(20, 60));
    await _hold(tester, const Duration(seconds: 1));
    await state.send('I have a dog. Suggest something.');
    await _hold(tester, const Duration(seconds: 1));
    expect(told(), isNot(contains('Singapore')));
    expect(find.byType(SuggestionRow), findsNothing);
    expect(state.current!.usesMemory, isFalse);
    state.newChat();
    expect(state.usesMemory, isTrue);
    await state.saveMemory(const Memory());
    expect(tester.takeException(), isNull);

    // A project's instructions and files go along with each question.
    await state.saveProject(
      const Project(id: 'p', name: 'House move', instructions: 'Be kind.'),
    );
    final project = state.projectOf('p')!;
    await state.addProjectFile(
      project,
      Attachment.text('lease.txt', 'The notice period is three months.'),
    );
    await state.addProjectFile(
      project,
      await readAttachment(await _write('two.pdf', _pdf())),
    );
    state.newChat(project: project);
    await state.send('notice period?');
    final sent = jsonEncode(requests.last);
    expect(sent, contains('three months'));
    expect(sent, contains('two.pdf'));
    expect(sent, contains('Be kind.'));
    await _hold(tester);
    expect(find.text('Looked in lease.txt, two.pdf'), findsOne);
    expect(tester.takeException(), isNull);
    await _screenshot(tester, 'project-chat');
    final context = tester.element(find.byType(Navigator).first);
    expect(context.mounted, isTrue);
    navigator.push(
      MaterialPageRoute<void>(builder: (_) => const ProjectPage(id: 'p')),
    );
    await _waitFor(tester, find.textContaining('2 pages'));
    await _hold(tester);
    expect(tester.takeException(), isNull);
    await _screenshot(tester, 'project');
    navigator.pop();
    await _hold(tester, const Duration(seconds: 1));
    expect(state.project, isNotNull);
    await tester.tap(find.byTooltip('New chat'));
    await _hold(tester, const Duration(seconds: 1));
    expect(state.project, isNull, reason: 'a new chat is outside of projects');
    expect(find.byTooltip('New chat'), findsNothing);
    await state.openChat(state.chats.first);
    await _hold(tester, const Duration(seconds: 1));

    // Reading aloud ends by itself, with the device's own voice.
    if (!isDesktop && voice.canSpeak) {
      state.newChat();
      await state.send('hello');
      await _hold(tester);
      await tester.tap(find.byTooltip('Read aloud').first);
      await _hold(tester, const Duration(seconds: 1));
      debugPrint('Speaking: ${voice.speaking != null}');
      for (var i = 0; i < 60 && voice.speaking != null; i++) {
        await _hold(tester, const Duration(seconds: 1));
      }
      expect(voice.speaking, isNull);
    }
    debugPrint('Voice: listen ${voice.canListen}, speak ${voice.canSpeak}');

    // A backup brings back everything, including keys.
    navigator.push(MaterialPageRoute<void>(builder: (_) => const BackupPage()));
    await _hold(tester, const Duration(seconds: 1));
    await _screenshot(tester, 'backup');
    navigator.pop();
    final backup = await state.backUp('correct horse');
    final chats = state.chats.length;
    final keys = [for (final s in state.toolServers) state.apiKeyOf(s.id)];
    expect(keys, isNot(contains('')));
    for (final p in [...state.providers]) {
      await state.deleteProvider(p);
    }
    for (final s in [...state.toolServers]) {
      await state.deleteToolServer(s.id);
    }
    await state.deleteProject(project);
    await state.deleteChat(state.chats.first);
    await _waitFor(tester, find.text('Restore a backup'));
    await _hold(tester, const Duration(seconds: 1));
    await _screenshot(tester, 'onboarding-restore');
    navigator.push(
      MaterialPageRoute<void>(builder: (_) => RestorePage(backup)),
    );
    await _waitFor(tester, find.byType(RestorePage));
    await _hold(tester, const Duration(seconds: 1));
    await tester.enterText(find.byType(EditableText).last, 'wrong');
    await tester.tap(find.byType(FilledButton).last);
    await _waitFor(tester, find.textContaining('password is wrong'));
    await _screenshot(tester, 'restore');
    await tester.tap(find.byType(EditableText).last);
    await _hold(tester, const Duration(seconds: 1));
    await tester.enterText(find.byType(EditableText).last, 'correct horse');
    await _hold(tester, const Duration(seconds: 1));
    await tester.tap(find.byType(FilledButton).last);
    await _waitFor(tester, find.text('Backup restored'));
    // It covers the buttons at the bottom for a moment.
    for (
      var i = 0;
      i < 20 && find.byType(SnackBar).evaluate().isNotEmpty;
      i++
    ) {
      await _hold(tester, const Duration(milliseconds: 500));
    }
    expect(state.chats, hasLength(chats));
    expect(state.projects.single.name, 'House move');
    expect(await state.projectFiles(state.projects.single), hasLength(2));
    expect([for (final s in state.toolServers) state.apiKeyOf(s.id)], keys);
    await state.send('still works');
    expect(jsonEncode(requests.last), contains('still works'));
    expect(tester.takeException(), isNull);

    if (isDesktop) {
      state.setThemeMode(ThemeMode.dark);
      await _hold(tester, const Duration(seconds: 1));
      await _screenshot(tester, 'chat-dark');
      await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded).last);
      await _waitFor(tester, find.text('Add server'));
      await _screenshot(tester, 'models');
      return;
    }

    // The least room there is: landscape, the keyboard and a long message.
    addTearDown(() => SystemChrome.setPreferredOrientations([]));
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
    ]);
    await _hold(tester);
    await tester.tap(find.byType(EditableText).first);
    await _hold(tester);
    expect(tester.takeException(), isNull);
    await tester.enterText(find.byType(EditableText).first, 'line\n' * 6);
    await _hold(tester);
    expect(tester.takeException(), isNull);
    expect(
      find.byIcon(Icons.arrow_upward_rounded).hitTestable(),
      findsOneWidget,
    );
    final button = find.ancestor(
      of: find.byIcon(Icons.arrow_upward_rounded),
      matching: find.byType(IconButton),
    );
    final view = tester.view;
    final screen = view.physicalSize.height / view.devicePixelRatio;
    final keyboard = view.viewInsets.bottom / view.devicePixelRatio;
    expect(
      tester.getBottomLeft(button).dy,
      lessThanOrEqualTo(screen - keyboard),
    );
    expect(tester.getTopLeft(button).dy, greaterThanOrEqualTo(0));

    // The title comes back with the room, and the text is still there.
    FocusManager.instance.primaryFocus?.unfocus();
    await _hold(tester);
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.textContaining('line'), findsWidgets);
  });
}

const _cards = '''
the cards

```chart
{"type":"line","title":"Price","unit":"USD","labels":["Jan 26","Feb 26","Mar 26","Apr 26","May 26"],"series":[{"name":"First","values":[181,192.5,174,208,225]},{"name":"Second","values":[120,null,131,140,133]}]}
```

```chart
{"type":"bar","title":"Sales","unit":"k","labels":["Q1","Q2","Q3"],"series":[{"name":"North","values":[12,-3,9]},{"name":"South","values":[7,8,15]}]}
```

```json
{"type":"pie","title":"Share","data":{"labels":["Rent","Food and everything else that is bought every week","Other"],"datasets":[{"data":[50,30,20]}]}}
```

```weather
{"place":"Singapore","unit":"°C","now":{"time":"2026-12-20T19:45","temperature":25.8,"feels_like":31,"condition":"overcast","humidity":95,"wind":"10.2 km/h"},"days":[{"date":"2026-12-20","low":24.7,"high":29,"condition":"showers","rain":96},{"date":"2026-12-21","low":24.6,"high":30.1,"condition":"partly cloudy","rain":10},{"date":"2026-12-22","low":24.1,"high":29.6,"condition":"thunderstorm","rain":100}]}
```
''';

/// Saves what the app draws. Phones are photographed from outside instead.
Future<void> _screenshot(WidgetTester tester, String name) async {
  if (!isDesktop) return;
  final view = tester.binding.renderViews.single;
  final layer = view.debugLayer! as OffsetLayer;
  final image = await layer.toImage(view.paintBounds);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  final file = File('${Directory.systemTemp.path}/open_spark_shots/$name.png');
  await file.create(recursive: true);
  await file.writeAsBytes(png!.buffer.asUint8List());
}

Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  final end = DateTime.now().add(const Duration(seconds: 30));
  while (finder.evaluate().isEmpty) {
    if (DateTime.now().isAfter(end)) fail('Not shown: $finder');
    await tester.pump(const Duration(milliseconds: 100));
  }
  // Let page and keyboard animations finish.
  await _hold(tester, const Duration(seconds: 1));
}

/// Whether GTK draws this app's title bar dark. Linux only.
bool _gtkIsDark() {
  final gtk = DynamicLibrary.process();
  final allocate = gtk
      .lookupFunction<
        Pointer<Uint8> Function(UintPtr),
        Pointer<Uint8> Function(int)
      >('g_malloc0');
  final settings = gtk
      .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
        'gtk_settings_get_default',
      );
  final read = gtk
      .lookupFunction<
        Void Function(
          Pointer<Void>,
          Pointer<Uint8>,
          VarArgs<(Pointer<Int32>, Pointer<Void>)>,
        ),
        void Function(
          Pointer<Void>,
          Pointer<Uint8>,
          Pointer<Int32>,
          Pointer<Void>,
        )
      >('g_object_get');
  final name = ascii.encode('gtk-application-prefer-dark-theme');
  final property = allocate(name.length + 1);
  property.asTypedList(name.length).setAll(0, name);
  final value = allocate(4).cast<Int32>();
  read(settings(), property, value, nullptr);
  return value.value != 0;
}

/// Keeps the screen still, also long enough for a screenshot.
Future<void> _hold(
  WidgetTester tester, [
  Duration time = const Duration(seconds: 4),
]) async {
  final end = DateTime.now().add(time);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// A model server that also offers one tool.
Future<HttpServer> _startServer(
  List<Map<String, Object?>> requests,
  List<Object?> toolCalls,
) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    final body = await utf8.decodeStream(request);
    final response = request.response;
    if (request.headers.value('authorization') != 'Bearer test-key') {
      response.statusCode = 401;
    } else if (request.uri.path == '/v1/models') {
      response.headers.contentType = ContentType.json;
      response.write(
        jsonEncode({
          'data': [
            {'id': 'test', 'root': 'Test/Model-7B', 'max_model_len': 32768},
          ],
        }),
      );
    } else if (request.uri.path == '/mcp') {
      final json = jsonDecode(body) as Map;
      final params = json['params'] as Map;
      if (json['method'] == 'tools/call') toolCalls.add(params['arguments']);
      response.headers.contentType = ContentType.json;
      response.write(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': json['id'],
          'result': switch (json['method']) {
            'server/discover' => {
              'supportedVersions': ['2026-07-28'],
              '_meta': {
                'io.modelcontextprotocol/serverInfo': {'name': 'Demo tools'},
              },
            },
            'tools/list' => {
              'tools': [
                {
                  'name': 'delete_page',
                  'title': 'Delete page',
                  'inputSchema': {'type': 'object'},
                  'annotations': {'destructiveHint': true},
                },
                {
                  'name': 'look_up',
                  'title': 'Look up',
                  'description': 'Finds facts about a subject.',
                  'inputSchema': {
                    'type': 'object',
                    'properties': {
                      'query': {'type': 'string'},
                    },
                  },
                },
              ],
            },
            _ => {
              'content': [
                {
                  'type': 'text',
                  'text':
                      'found ${(params['arguments'] as Map)['query']}\n\n'
                      'A page about cats\nhttps://cats.example/page',
                },
              ],
            },
          },
        }),
      );
    } else if (request.uri.path == '/v1/chat/completions') {
      final json = jsonDecode(body) as Map<String, Object?>;
      requests.add(json);
      final last = (json['messages']! as List).last as Map;
      final content = last['content'];
      final text = content is String
          ? content
          : (content as List).firstWhere((p) => p['type'] == 'text')['text'];
      response.headers.set('content-type', 'text/event-stream');
      final tools = json['tools'] as List?;
      final messages = json['messages']! as List;
      final neverStops = messages.any(
        (m) => (m as Map)['content'] == 'never stop',
      );
      // Like a real model that wasn't told that the tools are gone.
      final writesCall =
          neverStops &&
          tools == null &&
          requests[requests.length - 2]['tools'] != null;
      final wantsTool =
          tools != null &&
          (neverStops ||
              '$text'.contains('Find out:') &&
                  (messages.last as Map)['role'] != 'tool' ||
              messages.any((m) => (m as Map)['content'] == 'use the tool') &&
                  messages.where((m) => (m as Map)['role'] == 'tool').length <
                      2);
      for (final delta in [
        if (wantsTool)
          {
            'tool_calls': [
              {
                'index': 0,
                'id': 'call_1',
                'function': {
                  'name': ((tools.single as Map)['function'] as Map)['name'],
                  'arguments': '{"query":"cats"}',
                },
              },
            ],
          }
        else ...[
          {'reasoning_content': 'Thinking it over.'},
          if (writesCall)
            {
              'content':
                  'Let me look.<tool_call>\n<function=look_up>\n'
                  '</function>\n</tool_call>',
            }
          else if ('$text'.contains('Plan the research'))
            {'content': '1. Are cats calm?\n2. Are dogs loud?'}
          else if ('$text'.contains('Find out:'))
            {'content': 'Found out: yes (https://cats.example/page).'}
          else if ('$text'.contains('Write the report'))
            {'content': '**Cats win.** They are calmer.'}
          else if ('$text'.contains('Ask first.'))
            {
              'content':
                  'One thing first.\n\n```question\n'
                  '{"question":"What matters most to you?","options":'
                  '["Lowest price","Best condition","Longest warranty"]}\n```',
            }
          else if (RegExp(r'I have a (\w+)\. Suggest').firstMatch('$text')
              case final thing?)
            {
              'content':
                  'Lovely!\n\n```memory\n{"facts":["Has a ${thing[1]}"]}\n```',
            }
          else if ('$text'.startsWith('Write a preset'))
            {
              'content':
                  '{"name": "Blog writer", "instructions": "Be brief.", '
                  '"steps": [{"title": "Draft", "prompt": "Write it."}, '
                  '{"title": "Shorten", "prompt": "Halve it."}]}',
            }
          else ...[
            {'content': 'You said: '},
            {'content': '$text'},
          ],
        ],
      ]) {
        response.write(
          'data: ${jsonEncode({
            'choices': [
              {'delta': delta},
            ],
          })}\n\n',
        );
      }
      response.write(
        'data: {"choices":[{"delta":{},"finish_reason":"stop"}]}\n\n'
        'data: [DONE]\n\n',
      );
    } else {
      response.statusCode = 404;
    }
    await response.close();
  });
  return server;
}

Future<XFile> _write(String name, List<int> bytes) async {
  // The pickers on Android use this folder, not Dart's temporary one.
  final temporary = Platform.isAndroid
      ? Directory('${Directory.systemTemp.parent.path}/cache')
      : Directory.systemTemp;
  final folder = await temporary.createTemp('test');
  final file = File('${folder.path}/$name');
  await file.writeAsBytes(bytes);
  return XFile(file.path);
}

/// Red on the left and transparent on the right.
Future<List<int>> _png(int width, int height) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    ui.Rect.fromLTWH(0, 0, width / 2, height.toDouble()),
    ui.Paint()..color = const ui.Color(0xFFFF0000),
  );
  final image = await recorder.endRecording().toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

/// Two tall pages that are red in the top half. The second is turned sideways.
List<int> _pdf() {
  const drawing = '1 0 0 rg 0 200 200 200 re f';
  final objects = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>',
    for (final rotation in [0, 90])
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 400] '
          '/Rotate $rotation /Resources << >> /Contents 5 0 R >>',
    '<< /Length ${drawing.length} >>\nstream\n$drawing\nendstream',
  ];
  final out = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[];
  for (final (i, object) in objects.indexed) {
    offsets.add(out.length);
    out.write('${i + 1} 0 obj\n$object\nendobj\n');
  }
  final start = out.length;
  out.write('xref\n0 ${objects.length + 1}\n0000000000 65535 f \n');
  for (final offset in offsets) {
    out.write('${'$offset'.padLeft(10, '0')} 00000 n \n');
  }
  out.write(
    'trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\n'
    'startxref\n$start\n%%EOF\n',
  );
  return ascii.encode(out.toString());
}

Future<ui.Image> _decode(List<int> bytes) async {
  expect(bytes.take(2), [0xFF, 0xD8], reason: 'is a JPEG');
  final codec = await ui.instantiateImageCodec(Uint8List.fromList(bytes));
  return (await codec.getNextFrame()).image;
}

Future<List<int>> _pixel(ui.Image image, double x, double y) async {
  final data = (await image.toByteData())!;
  final at =
      ((y * image.height).floor() * image.width + (x * image.width).floor()) *
      4;
  return [for (var i = 0; i < 3; i++) data.getUint8(at + i)];
}

Future<bool> _isRed(ui.Image image, double x, double y) async {
  final [r, g, b] = await _pixel(image, x, y);
  return r > 200 && g < 70 && b < 70;
}

Future<bool> _isWhite(ui.Image image, double x, double y) async =>
    (await _pixel(image, x, y)).every((value) => value > 240);
