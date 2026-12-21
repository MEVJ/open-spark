import 'package:open_spark/src/data/models.dart';
import 'package:open_spark/src/data/question.dart';
import 'package:open_spark/src/data/research.dart';
import 'package:open_spark/src/data/sources.dart';
import 'package:test/test.dart';

Message _reply(String text, [List<ToolStep>? tools]) =>
    Message(isUser: false, text: text, tools: tools);

void main() {
  test('plans, searches for each question and reports', () {
    final messages = [
      Message(isUser: true, text: 'Which bike?'),
      startResearch(DateTime(2026, 12, 21)),
      _reply('Here is the plan:\n\n1. **Prices** now\n2) Tests\n- Shops'),
    ];
    final steps = <String>[];
    for (
      var step = nextResearchStep(messages);
      step != null;
      step = nextResearchStep(messages)
    ) {
      steps.add(step.step!);
      messages
        ..add(step)
        ..add(_reply('Found it.'));
    }
    expect(steps, [
      'Research 1 of 3: Prices now',
      'Research 2 of 3: Tests',
      'Research 3 of 3: Shops',
      'Research: Report',
    ]);
    expect(researchBehind(messages, messages.last), hasLength(9));
    expect(researchBehind(messages, messages[4]), isNull);
    expect(isInStep(messages), isFalse);

    // A second one in the same chat starts again.
    messages
      ..add(Message(isUser: true, text: 'And a helmet?'))
      ..add(startResearch(DateTime(2026, 12, 21)))
      ..add(_reply('1. Safety'));
    expect(nextResearchStep(messages)?.step, 'Research 1 of 1: Safety');
  });

  test('knows its step after a question', () {
    final messages = [
      Message(isUser: true, text: 'Which bike?'),
      startResearch(DateTime(2026, 12, 21)),
      _reply('```question\n{"question":"For what?","options":["City"]}\n```'),
      Message(isUser: true, text: 'City'),
      _reply('1. Prices\n2. Tests'),
    ];
    expect(researchStepOf(messages, 4), 'Research: Plan');
    expect(nextResearchStep(messages)?.step, 'Research 1 of 2: Prices');
    messages.add(Message(isUser: true, text: 'Thanks'));
    messages.add(_reply('Welcome'));
    expect(researchStepOf(messages, 6), isNull);
  });

  test('a report without a plan is better than nothing', () {
    final messages = [
      startResearch(DateTime(2026, 12, 21)),
      _reply('I know this already.'),
    ];
    expect(nextResearchStep(messages)?.step, 'Research: Report');
  });

  test('a report lists the pages that the findings used', () {
    const result =
        '1. Used\nhttps://a.example/x\nText\n\n2. Unused\nhttps://b.example/';
    final behind = [
      startResearch(DateTime(2026, 12, 21)),
      _reply('1. Prices'),
      Message(isUser: true, step: 'Research 1 of 1: Prices'),
      _reply('It costs 5 (https://a.example/x).', [
        const ToolStep('Search', '{}', result),
      ]),
    ];
    expect(
      [for (final s in sourcesOf(_reply('5.'), behind: behind)) s.title],
      ['Used'],
    );
  });

  test('finds the pages when findings leave out the https', () {
    const result =
        'Good\nhttps://www.a.example/good\n\nOther\nhttps://a.example/goodbye'
        '\n\nSite\nhttps://b.example/long/page\n\nUnused\nhttps://c.example/x';
    List<String> titles(String finding) => [
      for (final s in sourcesOf(
        _reply('5.'),
        behind: [
          _reply(finding, [const ToolStep('Search', '{}', result)]),
        ],
      ))
        s.title,
    ];
    expect(titles('Costs 5 — a.example/good; B.example (May).'), [
      'Good',
      'Site',
    ]);
    // Better too many than none.
    expect(titles('Costs 5.'), hasLength(4));
  });
}
