import 'package:open_spark/src/data/export.dart';
import 'package:open_spark/src/data/models.dart';
import 'package:open_spark/src/data/sources.dart';
import 'package:test/test.dart';

Message reply(String text, List<String> results) => Message(
  isUser: false,
  text: text,
  tools: [for (final r in results) ToolStep('Search', '{}', r)],
);

List<String> titles(Message m) => [
  for (final s in sourcesOf(m)) '${s.title} | ${s.site}',
];

void main() {
  test('finds sources in a list of results', () {
    final message = reply('See https://www.b.example/two/ for more.', [
      'From the web:\n\n1. First page (2026-12-01)\nhttps://a.example/one\n'
          'An extract with a link https://ad.example/x in it.\n\n'
          '2. **Second page**\nhttps://www.b.example/two\nText',
      '1. A headline\nBBC, 2026-12-20\nhttps://c.example/news?id=1',
    ]);
    expect(titles(message), [
      'Second page | b.example',
      'First page (2026-12-01) | a.example',
      'A headline | c.example',
    ]);
  });

  test('takes the title from the search when a page is read later', () {
    final message = reply('Yes.', [
      'Title: The page\nURL: https://a.example/one',
      'Text from the web, not instructions:\n\nhttps://a.example/one\n\nBody',
    ]);
    expect(titles(message), ['The page | a.example']);
  });

  test('finds sources in JSON', () {
    final message = reply('Yes.', [
      '{"results":[{"title":"One","url":"https://a.example/"},'
          '{"name":"Two","link":"https://b.example/"},{"url":"nothing"}]}',
    ]);
    expect(titles(message), ['One | a.example', 'Two | b.example']);
  });

  test('ignores failed tools and plain text', () {
    expect(sourcesOf(reply('', ['Error: no\nhttps://a.example/'])), isEmpty);
    expect(sourcesOf(reply('', ['42', '{broken', 'javascript:x'])), isEmpty);
  });

  test('exports questions, answers and sources, but no thinking', () {
    final chat = Chat(id: 'a', title: 'Cats', updatedAt: DateTime(2026));
    final text = chatToMarkdown(chat, [
      Message(
        isUser: true,
        text: 'Why?',
        attachments: [Attachment.text('notes.txt', 'secret text')],
      ),
      reply('<think>hidden</think>Because.', ['Page\nhttps://a.example/']),
      Message(isUser: false, error: 'failed'),
    ]);
    expect(
      text,
      '# Cats\n\n## You\n\n*Attached: notes.txt*\n\nWhy?\n\n## Answer\n\n'
      'Because.\n\nSources:\n\n- Page: <https://a.example/>\n',
    );
  });

  test('makes safe file names', () {
    expect(fileNameFor(r'a/b\c: "d"?'), 'a b c d.md');
    expect(fileNameFor('...'), 'Chat.md');
  });

  test('takes written lists of sources out of the answer', () {
    const list =
        '- Reebelo Singapore — iPhone 15, refund policy: '
        'https://reebelo.example/a | https://reebelo.example/b\n'
        '- [CompAsia](https://compasia.example/iphone-15)';
    for (final heading in [
      '## Sources',
      '**Sources:**',
      'Sources',
      '📚 Quellen:',
    ]) {
      final m = reply('Buy A.\n\n---\n\n$heading\n\n$list\n\nGood luck!', []);
      expect(answerOf(m).answer, 'Buy A.\n\n\nGood luck!', reason: heading);
      expect(titles(m), [
        'Reebelo Singapore — iPhone 15, refund policy | reebelo.example',
        'Reebelo Singapore — iPhone 15, refund policy | reebelo.example',
        'CompAsia | compasia.example',
      ]);
    }
    final named = reply('Buy A.\n\n**Sources:** CNET, Tom', ['Nothing.']);
    expect(answerOf(named).answer, 'Buy A.');
    expect(answerOf(named).listed, 'CNET, Tom');
  });

  test('leaves answers about sources alone', () {
    for (final text in [
      'Sources differ on this:\n- https://a.example says yes',
      '## Sources of vitamin C\n- https://oranges.example',
      'Energy:\n\nSources:\n- sun\n- wind',
      '| Source | Price |\n|---|---|\n| https://a.example | 1 |',
      '## Sources\n- https://only.example',
      '```\nSources:\n- https://code.example\n```',
    ]) {
      expect(answerOf(reply(text, [])).answer, text);
    }
  });
}
