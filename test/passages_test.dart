import 'package:open_spark/src/data/passages.dart';
import 'package:test/test.dart';

void main() {
  String filler(String topic) => List.generate(
    60,
    (i) => 'Paragraph $i is about $topic and says little that is new.',
  ).join('\n\n');

  final files = [
    (
      name: 'lease.pdf',
      text:
          '${filler('gardens')}\n\nThe notice period is three months.\n\n'
          '${filler('parking')}',
    ),
    (name: 'notes.txt', text: filler('holidays')),
  ];

  test('sends small files whole', () {
    final found = findPassages(
      [(name: 'a.txt', text: 'One'), (name: 'empty.txt', text: ' ')],
      'anything',
      budget: 1000,
    )!;
    expect(found.files, ['a.txt']);
    expect(found.prompt, contains('<document name="a.txt">\nOne\n</document>'));
  });

  test('finds the passage that answers, within the budget', () {
    final found = findPassages(
      files,
      'How long are the notice periods?',
      budget: 3000,
    )!;
    expect(found.files, ['lease.pdf']);
    expect(found.prompt, contains('three months'));
    expect(found.prompt, contains('notes.txt'), reason: 'lists all files');
    expect(found.prompt.length, lessThan(3800));
  });

  test('shows the start of the files when nothing matches', () {
    final found = findPassages(files, 'xyzzy', budget: 3000)!;
    expect(found.files, ['lease.pdf', 'notes.txt']);
    expect(found.prompt, contains('Paragraph 0 is about gardens'));
  });

  test('searches languages without spaces', () {
    final found = findPassages(
      [(name: 'a', text: '${'天気はとても良いです。' * 200}契約期間は二年です。${'犬が好きです。' * 200}')],
      '契約期間は？',
      budget: 1500,
    )!;
    expect(found.prompt, contains('契約期間は二年'));
  });

  test('keeps all text when splitting', () {
    for (final text in [filler('cats'), 'x' * 5000, '😀' * 2001]) {
      String tight(String s) => s.replaceAll(RegExp(r'\s'), '');
      final parts = splitPassages(text);
      expect(parts.every((p) => p.length <= 1200), isTrue);
      expect(tight(parts.join()), tight(text));
    }
  });

  test('has nothing to say without files', () {
    expect(findPassages([], 'Hi', budget: 1000), isNull);
  });
}
