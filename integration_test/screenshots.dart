import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show min;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_spark/main.dart' as app;
import 'package:open_spark/src/data/attachments.dart';
import 'package:open_spark/src/data/memory.dart';
import 'package:open_spark/src/data/models.dart';
import 'package:open_spark/src/data/schedule.dart';
import 'package:open_spark/src/net/allowed_hosts.dart';
import 'package:open_spark/src/platform.dart';
import 'package:open_spark/src/ui/app.dart';
import 'package:open_spark/src/ui/backup_page.dart';
import 'package:open_spark/src/ui/memory_page.dart';
import 'package:open_spark/src/ui/project_page.dart';
import 'package:open_spark/src/ui/settings_page.dart';
import 'package:open_spark/src/ui/tasks_page.dart';

/// Takes the pictures for the README and the website: every screen in light
/// and dark, with example answers from a stand-in server. The name doesn't end
/// in _test, so that it only runs when asked for.
///
/// Computers save the pictures themselves. For phones, tool/phone_shots.py
/// takes them from outside, which includes the status bar.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('screenshots', timeout: const Timeout(Duration(minutes: 10)), (
    tester,
  ) async {
    final server = await _serve();
    addTearDown(() => server.close(force: true));
    final address = 'http://127.0.0.1:${server.port}';

    await app.main();
    await _waitFor(tester, find.text('Connect your model'));
    final state = tester.widget<ChatApp>(find.byType(ChatApp)).state;

    Future<void> shoot(String name) async {
      for (final mode in [ThemeMode.dark, ThemeMode.light]) {
        state.setThemeMode(mode);
        await _hold(tester, 1200);
        await _shoot(tester, '$name-${mode.name}');
      }
      expect(tester.takeException(), isNull, reason: name);
    }

    Future<void> ask(String text, {List<Attachment> files = const []}) async {
      state.newChat();
      await _hold(tester, 300);
      unawaited(state.send(text, attachments: files));
      await _hold(tester, 2500);
    }

    Future<void> openMenu() async {
      if (!isDesktop) await tester.tap(find.byIcon(Icons.menu));
      await _waitFor(tester, find.text('Settings'));
    }

    await shoot('start');
    await state.saveProvider(
      name: 'Home server',
      url: address,
      apiKey: 'example',
    );
    await state.savePreset(
      const Preset(
        id: 'writer',
        name: 'Writing helper',
        instructions: 'Keep my tone and make every sentence shorter.',
      ),
    );
    await state.savePreset(
      const Preset(
        id: 'code',
        name: 'Code review',
        instructions: 'Look for bugs first, then style.',
      ),
    );
    await _waitFor(tester, find.text('What are you working on?'));
    await shoot('welcome');

    const move = Project(
      id: 'move',
      name: 'House move',
      instructions: 'We move on 1 March. Keep answers short.',
    );
    await state.saveProject(move);
    await state.saveProject(const Project(id: 'garden', name: 'Garden'));
    for (final (name, text) in [
      ('Rental contract.docx', _contract),
      ('Moving company offer.txt', 'Friendly Movers, 4 hours, 2 people. ' * 30),
    ]) {
      await state.addProjectFile(move, Attachment.text(name, text));
    }

    for (final title in [
      'Ideas for a rainy weekend',
      'Reply to the landlord',
      'Plan a week of dinners',
    ]) {
      await ask(title);
    }
    await state.pinChat(state.chats.first, true);

    await ask('Find duplicate files with Python');
    await shoot('chat');

    final receipt = await readAttachment(await _receipt(), isPhoto: true);
    await ask('What did I spend the most on?', files: [receipt]);
    await shoot('photo');

    await ask('How did my electricity use change this year?');
    await shoot('chart');

    await ask('What is the weather this week?');
    await shoot('weather');

    final tools = await state.saveToolServer(
      name: 'Web tools',
      url: '$address/mcp',
      apiKey: '',
    );
    final [search, page, _] = tools.tools;
    await state.setToolAccess(tools.id, ToolAccess.ask, search);
    await state.setToolAccess(tools.id, ToolAccess.always, page);
    await ask('How tall is Mount Fuji?');
    await _waitFor(tester, find.text('This reply'));
    await shoot('permission');
    await tester.tap(find.text('This reply'));
    await _waitFor(tester, find.text('2 sources'));
    await tester.tap(find.text('2 sources'));
    await _hold(tester, 1000);
    await shoot('sources');

    await state.setToolAccess(tools.id, ToolAccess.always, search);
    state
      ..newChat()
      ..setResearch(true);
    unawaited(state.send('Should I climb Mount Fuji in September?'));
    await _waitFor(
      tester,
      find.textContaining('Early September', findRichText: true),
    );
    await _waitFor(tester, find.text('2 sources'));
    await _hold(tester, 1500);
    await shoot('research');
    await state.setToolAccess(tools.id, ToolAccess.ask, search);

    final mail = await state.saveToolServer(
      name: 'Mail',
      url: '$address/mail',
      apiKey: '',
    );
    await state.setToolAccess(mail.id, ToolAccess.ask);
    await ask('Tell Ann that I will be there at five.');
    await _waitFor(tester, find.text('Allow once'));
    await shoot('change');
    await tester.tap(find.text("Don't allow"));
    await _hold(tester, 1500);
    await state.deleteToolServer(mail.id);

    await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded).last);
    await _waitFor(tester, find.text('Add server'));
    await shoot('models');
    await tester.tapAt(const Offset(20, 60));
    await _hold(tester, 1000);

    await tester.tap(find.byTooltip('Presets'));
    await _waitFor(tester, find.text('No preset'));
    await shoot('presets');
    await tester.tapAt(const Offset(20, 60));
    await _hold(tester, 1000);

    state.newChat();
    await _hold(tester, 1000);
    await tester.tap(find.byTooltip('Presets'));
    await _waitFor(tester, find.text('New preset'));
    await tester.tap(find.text('New preset'));
    await _waitFor(tester, find.text('Write preset'));
    await tester.enterText(
      find.byType(EditableText).last,
      'Turn my notes into a blog post. Plan it first, then write it, then '
      'make it shorter and friendlier.',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await _hold(tester, 1000);
    await shoot('preset-wish');
    await tester.tap(find.text('Write preset'));
    await _waitFor(tester, find.text('Change preset'));
    await shoot('preset-draft');
    await tester.tap(find.text('Save'));
    await _hold(tester, 1000);
    unawaited(state.send('Notes: balcony tomatoes, 6 pots, too much water'));
    await _waitFor(tester, find.textContaining('Step 3 of 3'));
    await _hold(tester, 3000);
    await shoot('preset-steps');

    const buy = Preset(
      id: 'buy',
      name: 'Buy well',
      steps: [
        PresetStep(title: 'Needs', prompt: 'Ask what matters most.'),
        PresetStep(title: 'Compare', prompt: 'Compare the offers.'),
      ],
    );
    await state.savePreset(buy);
    state
      ..newChat()
      ..usePreset(buy);
    unawaited(state.send('Find me a used phone'));
    await _waitFor(tester, find.text('Type something else…'));
    await _hold(tester, 2000);
    await shoot('question');

    await state.saveMemory(
      const Memory(
        about:
            'I live in Miami. Prices in dollars, metric units and short '
            'answers, please.',
        facts: ['Works as a teacher', 'Prefers trains to cars'],
      ),
    );
    await ask('We have two kids, 5 and 8. What can we do on a rainy Sunday?');
    await shoot('memory-ask');
    await tester.tap(find.text('Save'));
    await _hold(tester, 500);

    state.newChat(project: move);
    unawaited(state.send('How much notice do I have to give?'));
    await _hold(tester, 2500);
    await shoot('project-chat');

    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    navigator.push(
      MaterialPageRoute<void>(builder: (_) => const ProjectPage(id: 'move')),
    );
    await _waitFor(tester, find.text('Rental contract.docx'));
    await shoot('project');
    navigator.pop();
    await _hold(tester, 1000);
    navigator.push(MaterialPageRoute<void>(builder: (_) => const MemoryPage()));
    await _waitFor(tester, find.text('Remembered'));
    await shoot('memory');
    navigator.pop();
    await _hold(tester, 1000);
    navigator.push(MaterialPageRoute<void>(builder: (_) => const BackupPage()));
    await _waitFor(tester, find.text('Save backup'));
    await tester.enterText(find.byType(EditableText).first, 'a long password');
    await tester.enterText(find.byType(EditableText).last, 'a long password');
    FocusManager.instance.primaryFocus?.unfocus();
    await _hold(tester, 1000);
    await shoot('backup');
    navigator.pop();
    await _hold(tester, 1000);

    for (final (id, prompt, minute, days, isResearch) in [
      (
        'news',
        'Summarize the most important news',
        420,
        {1, 2, 3, 4, 5},
        false,
      ),
      ('dinner', 'Plan five quick dinners', 600, {6}, false),
      ('phones', 'What changed in used phone prices?', 1080, {7}, true),
    ]) {
      await state.saveTask(
        ScheduledTask(
          id: id,
          prompt: prompt,
          minute: minute,
          days: days,
          isResearch: isResearch,
          allowed: {tools.id},
        ),
      );
    }
    navigator.push(MaterialPageRoute<void>(builder: (_) => const TasksPage()));
    await _waitFor(tester, find.text('New task'));
    await shoot('tasks');
    await tester.tap(find.textContaining('important news'));
    await _waitFor(tester, find.text('Run now'));
    await shoot('task');
    navigator
      ..pop()
      ..pop();
    await _hold(tester, 1000);

    if (!isDesktop) {
      await openMenu();
      await shoot('history');
      await tester.tap(find.text('Settings'));
    } else {
      await tester.tap(find.text('Settings'));
    }
    await _waitFor(tester, find.byType(SettingsPage));
    await shoot('settings');

    Future<void> show(Finder finder) async {
      await tester.scrollUntilVisible(
        finder,
        150,
        scrollable: find
            .descendant(
              of: find.byType(SettingsPage),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await _hold(tester, 500);
    }

    await show(find.text('Web tools'));
    await tester.tap(find.text('Web tools'));
    await _waitFor(tester, find.text('All tools'));
    await shoot('tools');
    await tester.pageBack();
    await _hold(tester, 1000);
    await show(find.text('Report a reply or a problem'));
    await shoot('privacy');
    await tester.tap(find.text('Usage'));
    await _waitFor(tester, find.byType(UsagePage));
    await shoot('usage');
  });
}

Future<void> _shoot(WidgetTester tester, String name) async {
  if (!isDesktop) {
    // Answers once the picture is taken.
    final address = Uri.parse('http://127.0.0.1:8097/$name');
    await AllowedHosts.whileTesting(address, () async {
      final client = HttpClient();
      final request = await client.postUrl(address);
      await (await request.close()).drain<void>();
      client.close();
    });
    return;
  }
  final view = tester.binding.renderViews.single;
  final layer = view.debugLayer! as OffsetLayer;
  final image = await layer.toImage(view.paintBounds, pixelRatio: 2);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  final file = File('${Directory.systemTemp.path}/open_spark_shots/$name.png');
  await file.create(recursive: true);
  await file.writeAsBytes(png!.buffer.asUint8List());
}

Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  final end = DateTime.now().add(const Duration(seconds: 20));
  while (finder.evaluate().isEmpty) {
    if (DateTime.now().isAfter(end)) fail('Not shown: $finder');
    await tester.pump(const Duration(milliseconds: 100));
  }
  await _hold(tester, 1000);
}

Future<void> _hold(WidgetTester tester, int milliseconds) async {
  final end = DateTime.now().add(Duration(milliseconds: milliseconds));
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// A photo of an invented receipt.
Future<XFile> _receipt() async {
  const lines = [
    ('Coffee beans', '18.50'),
    ('Olive oil', '14.20'),
    ('Bread', '4.80'),
    ('Tomatoes', '3.60'),
    ('Cheese', '9.90'),
    ('Total', '51.00'),
  ];
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)
    ..drawColor(const Color(0xFF8A6B4F), ui.BlendMode.src)
    ..drawRect(
      const Rect.fromLTWH(112, 52, 600, 720),
      Paint()..color = const Color(0x55000000),
    )
    ..drawRect(
      const Rect.fromLTWH(100, 40, 600, 720),
      Paint()..color = const Color(0xFFFDFCF8),
    );
  void write(String text, double x, double y, double size, {bool end = false}) {
    final painter = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: size,
          fontWeight: FontWeight.w500,
          color: const Color(0xFF222222),
        ),
      ),
    )..layout();
    painter.paint(canvas, Offset(end ? x - painter.width : x, y));
  }

  write('Corner Grocery', 150, 90, 52);
  for (final (i, (name, price)) in lines.indexed) {
    final y = 220.0 + i * 80 + (i == 5 ? 20 : 0);
    write(name, 150, y, 40);
    write(price, 650, y, 40, end: true);
  }
  final image = await recorder.endRecording().toImage(800, 800);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  // The pickers on Android use this folder, not Dart's temporary one.
  final folder = Platform.isAndroid
      ? Directory('${Directory.systemTemp.parent.path}/cache')
      : Directory.systemTemp;
  final file = File('${(await folder.createTemp('shots')).path}/receipt.png');
  await file.writeAsBytes(png!.buffer.asUint8List());
  return XFile(file.path);
}

const _code = '''
This compares the **contents** of the files, so copies are found even when they have different names.

```python
from collections import defaultdict
from hashlib import sha256
from pathlib import Path

def duplicates(folder):
    same = defaultdict(list)
    for file in Path(folder).rglob("*"):
        if file.is_file():
            data = file.read_bytes()
            key = sha256(data).digest()
            same[key].append(file)
    groups = same.values()
    return [g for g in groups if g[1:]]
```

Nothing is deleted. Check the list first, then decide.
''';

const _spending = '''
**Coffee beans** cost the most: 18.50, which is 36% of the total.

| Item | Price |
|---|---|
| Coffee beans | 18.50 |
| Olive oil | 14.20 |
| Cheese | 9.90 |
''';

const _electricity = '''
You used **17% less** than last year. The big drop came in June.

```chart
{"type":"line","title":"Electricity use","unit":"kWh","labels":["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"],"series":[{"name":"2025","values":[402,388,431,458,487,502,498,490,462,441,415,408]},{"name":"2026","values":[395,380,418,436,441,366,358,352,340,338,331,326]}]}
```
''';

const _weather = '''
Warm, with rain on most days. **Wednesday** is the best day to be outside.

```weather
{"place":"Miami","unit":"°C","now":{"time":"2026-12-20T10:00","temperature":28,"feels_like":32,"condition":"partly cloudy","humidity":78,"wind":"11 km/h"},"days":[{"date":"2026-12-20","low":25,"high":30,"condition":"showers","rain":70},{"date":"2026-12-21","low":24,"high":29,"condition":"thunderstorm","rain":90},{"date":"2026-12-22","low":24,"high":30,"condition":"rain","rain":80},{"date":"2026-12-23","low":25,"high":32,"condition":"clear","rain":15},{"date":"2026-12-24","low":25,"high":31,"condition":"partly cloudy","rain":35}]}
```
''';

final _contract =
    '${'The flat has three rooms and a balcony. ' * 40}\n\n'
    'Either side can end this contract with three months of notice.';

const _notice = '''
**Three months**, according to your rental contract.

To leave on 1 March, you have to give notice by **1 December**.
''';

const _blogPreset = '''
{"name": "Notes to blog post", "instructions": "Turn my notes into a blog post. Use only what the notes say, in plain and friendly English.", "steps": [
{"title": "Plan", "prompt": "List the main point and three short sections."},
{"title": "Draft", "prompt": "Write the full post from the plan."},
{"title": "Shorter and friendlier", "prompt": "Cut the draft by a third and make it warmer. Give only the final post."}]}
''';

const _researchPlan = '''
1. When are the trails open?
2. What is the weather like in September?
3. How crowded is it?
''';

const _finding = '''
The official season ends around 10 September: https://en.wikipedia.org/wiki/Mount_Fuji
Crowds are thinner after August: https://www.britannica.com/place/Mount-Fuji
''';

const _researchReport = '''
**Early September, yes.** The trails close around 10 September, and the summer crowds are gone by then.

| | Early | Late |
|---|---|---|
| Trails | Open | Closed |
| Summit | About 5 °C | Near 0 °C |
| Huts | Open | Closed |

Book a hut ahead and keep a spare day, since typhoons are common.
''';

const _rainy = '''
Three ideas near you that stay dry:

1. **Frost Museum of Science**: hands-on for both ages. Go early, it fills up.
2. **Miami Children's Museum**: pretend shops and boats, great for a 5-year-old.
3. **Den and film night at home**: blankets, torches and popcorn, \$5 at most.

Buy tickets online first, as everyone goes when it rains.

```memory
{"facts": ["Has two kids, 5 and 8"]}
```''';

const _question = '''
I can compare used phones for you. One thing first:

```question
{"question": "What matters most to you?", "options": ["Lowest price", "Best condition", "Longest warranty"]}
```
''';

const _plan = '''
1. Six pots on a small balcony
2. The mistake: too much water
3. What to do instead
''';

const _draft = '''
Growing tomatoes on a balcony is possible in six pots. The most common mistake is watering them too much, which harms the roots.
''';

const _post = '''
**Six pots, one mistake**

You don't need a garden to grow tomatoes. Six pots on my balcony did it! I only got one thing wrong: I watered them far too much.
''';

const _fuji = '''
Mount Fuji is **3,776 metres** (12,388 feet) tall. It is the highest mountain in Japan.
''';

const _pages = '''
Mount Fuji - Wikipedia
https://en.wikipedia.org/wiki/Mount_Fuji

Mount Fuji | Britannica
https://www.britannica.com/place/Mount-Fuji
''';

Future<HttpServer> _serve() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 8000);
  server.listen((request) async {
    final body = await utf8.decodeStream(request);
    final response = request.response;
    final json = body.isEmpty ? const {} : jsonDecode(body) as Map;
    void answer(Object? value) {
      response.headers.contentType = ContentType.json;
      response.write(jsonEncode(value));
    }

    switch (request.uri.path) {
      case '/v1/models':
        answer({
          'data': [
            for (final (id, root) in [
              ('qwen', 'Qwen/Qwen4-35B'),
              ('gemma', 'google/gemma-4-26b'),
            ])
              {'id': id, 'root': root, 'max_model_len': 131072},
          ],
        });
      case '/tokenize':
        final variables = json['chat_template_kwargs'] as Map;
        final effort = variables['reasoning_effort'];
        final known = [null, 'low', 'medium', 'high'].indexOf(effort);
        if (known < 0) {
          response.statusCode = 400;
        } else {
          answer({
            'tokens': [known, variables['enable_thinking'] == false ? 0 : 1],
          });
        }
      case '/mcp' || '/mail':
        final isMail = request.uri.path == '/mail';
        final params = json['params'] as Map? ?? const {};
        answer({
          'jsonrpc': '2.0',
          'id': json['id'],
          'result': switch (json['method']) {
            'server/discover' => {
              'supportedVersions': ['2026-07-28'],
              '_meta': {
                'io.modelcontextprotocol/serverInfo': {'name': 'Web tools'},
              },
            },
            'tools/list' when isMail => {
              'tools': [
                {
                  'name': 'send_mail',
                  'title': 'Send mail',
                  'inputSchema': {'type': 'object'},
                  'annotations': {'readOnlyHint': false},
                },
              ],
            },
            'tools/list' => {
              'tools': [
                for (final (name, title, about) in [
                  ('web_search', 'Web search', 'Searches the web.'),
                  ('read_page', 'Read a page', 'Reads the text of a web page.'),
                  ('news', 'News', 'Finds the latest headlines.'),
                ])
                  {
                    'name': name,
                    'title': title,
                    'description': about,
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
                {'type': 'text', 'text': params.isEmpty ? '' : _pages},
              ],
            },
          },
        });
      case '/v1/chat/completions':
        final messages = (json['messages'] as List).cast<Map>();
        final question = jsonEncode(
          messages.lastWhere((m) => m['role'] == 'user')['content'],
        );
        final isLetter = question.contains('Tell Ann');
        final tools = json['tools'] as List? ?? const [];
        final search = tools
            .map((t) => ((t as Map)['function'] as Map)['name'] as String)
            .where((name) => name.contains('web_search') || isLetter)
            .firstOrNull;
        final searches =
            search != null &&
            (isLetter ||
                question.contains('Fuji') ||
                question.contains('Find out:')) &&
            !messages.any((m) => m['role'] == 'tool');
        final text = switch (question) {
          final q when q.contains('Write a preset') => _blogPreset,
          final q when q.contains('Plan the research') => _researchPlan,
          final q when q.contains('Find out:') => _finding,
          final q when q.contains('Write the report') => _researchReport,
          final q when q.contains('two kids') => _rainy,
          final q when q.contains('what matters most') => _question,
          final q when q.contains('Step 1 of') => _plan,
          final q when q.contains('Step 2 of') => _draft,
          final q when q.contains('Step 3 of') => _post,
          final q when q.contains('notice') => _notice,
          final q when q.contains('Python') => _code,
          final q when q.contains('spend') => _spending,
          final q when q.contains('electricity') => _electricity,
          final q when q.contains('weather') => _weather,
          final q when q.contains('Fuji') => _fuji,
          _ => 'Here are a few ideas to start with.',
        };
        response.bufferOutput = false;
        response.headers.set(
          'content-type',
          'text/event-stream; charset=utf-8',
        );
        for (final choice in [
          {
            'delta': {'reasoning_content': 'Let me think about that.'},
          },
          if (searches)
            {
              'delta': {
                'tool_calls': [
                  {
                    'index': 0,
                    'id': 'call_1',
                    'function': {
                      'name': isLetter ? 'send_mail' : search,
                      'arguments': isLetter
                          ? '{"to":"ann@example.com","text":"Hi Ann, '
                                'I will be there at five. See you soon!"}'
                          : '{"query":"Mount Fuji height"}',
                    },
                  },
                ],
              },
            }
          else
            // In pieces, so that the usage page shows a believable speed.
            for (var i = 0; i < text.length; i += 1 + text.length ~/ 12)
              {
                'delta': {
                  'content': text.substring(
                    i,
                    min(text.length, i + 1 + text.length ~/ 12),
                  ),
                },
              },
          {'delta': <String, Object?>{}, 'finish_reason': 'stop'},
        ]) {
          response.write(
            'data: ${jsonEncode({
              'choices': [choice],
            })}\n\n',
          );
          await response.flush();
          await Future<void>.delayed(const Duration(milliseconds: 120));
        }
        final usage = {
          'prompt_tokens': 640,
          'completion_tokens': 45 + text.length ~/ 40,
        };
        response.write(
          'data: ${jsonEncode({'choices': <Object?>[], 'usage': usage})}\n\n'
          'data: [DONE]\n\n',
        );
      default:
        response.statusCode = 404;
    }
    await response.close();
  });
  return server;
}
