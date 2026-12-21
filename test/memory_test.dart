import 'package:open_spark/src/data/memory.dart';
import 'package:open_spark/src/data/models.dart';
import 'package:open_spark/src/data/sources.dart';
import 'package:test/test.dart';

const _json = '{"facts":["Lives in Berlin"]}';

List<String> _asked(String block, [Memory memory = const Memory()]) => [
  for (final s in worthAsking(
    splitMemory('Sure.\n\n```memory\n$block\n```').found,
    memory,
  ))
    [s.fact, ?s.replaces].join(' < '),
];

void main() {
  test('takes suggestions out of the answer', () {
    for (final end in ['\n```', '\n```\n', '```', '']) {
      final split = splitMemory('Welcome!\n\n```memory\n$_json$end');
      expect(split.answer, 'Welcome!', reason: end);
      expect(split.found.single.fact, 'Lives in Berlin', reason: end);
    }
    // Nothing of it shows while it is being written.
    for (final part in ['```memory', '```memory\n{"fac']) {
      final split = splitMemory('Welcome!\n\n$part');
      expect(split.answer, 'Welcome!', reason: part);
      expect(split.found, isEmpty);
    }
    const other = 'My memory is bad.\n```json\n{"memory":1}\n```';
    expect(splitMemory(other).answer, other);
    expect(
      answerOf(Message(isUser: false, text: 'Hi.\n```memory\n$_json\n```'))
          .answer,
      'Hi.',
    );
  });

  test('reads what models write', () {
    expect(_asked('["Lives in Rome."]'), ['Lives in Rome']);
    expect(_asked('{"fact":"Lives in Rome"}'), ['Lives in Rome']);
    expect(_asked('{"facts":[{"fact":"Lives in Rome"}]}'), ['Lives in Rome']);
    expect(_asked('{"facts":[1,null]}'), isEmpty);
    expect(_asked('no'), isEmpty);
    expect(_asked('{"facts":["A cat","B dog","C cow"]}'), hasLength(2));
  });

  test('a new fact takes the place of the old one', () {
    const memory = Memory(facts: ['Has a cat', 'Works as a teacher']);
    for (final block in [
      '{"facts":["Works as a nurse","Likes tea"],'
          '"replaces":"works as a teacher"}',
      r'{"facts":["Works as a nurse (replaces \"Works as a teacher\")",'
          '"Likes tea"]}',
    ]) {
      expect(_asked(block, memory), [
        'Works as a nurse < Works as a teacher',
        'Likes tea',
      ]);
    }
    expect(
      memory.withFact('Works as a nurse', replaces: 'Works as a teacher').facts,
      ['Has a cat', 'Works as a nurse'],
    );
    expect(_asked('{"facts":["Has a dog"],"replaces":"?"}', memory), [
      'Has a dog',
    ]);
  });

  test("doesn't ask about what is known, declined or secret", () {
    const memory = Memory(
      about: 'I live in Singapore. I never eat meat.',
      facts: ['Drives a Tesla Model 3'],
    );
    for (final known in [
      'Lives in Singapore',
      'drives a Tesla',
      'My password is miso',
      'Passport number 1234 5678 9',
      'See https://example.com',
    ]) {
      expect(_asked('["$known"]', memory), isEmpty, reason: known);
    }
    expect(_asked('["Eats meat"]', memory), ['Eats meat']);
    expect(_asked('["Lives in Singapore with two kids"]', memory), isNotEmpty);
    expect(
      worthAsking(
        const [Suggestion('Likes tea.')],
        memory,
        declined: {declinedKey('likes tea')},
      ),
      isEmpty,
    );
  });

  test('stays small', () {
    var memory = const Memory();
    for (var i = 0; i < 100; i++) {
      memory = memory.withFact('Fact number $i');
    }
    expect(memory.facts, hasLength(Memory.maxFacts));
    expect(tidyFact('word ' * 100).length, lessThanOrEqualTo(Memory.maxFact));
    expect(const Memory().withFact('  ').isEmpty, isTrue);
  });

  test('keeps its content, and what was suggested', () {
    const memory = Memory(isOn: false, about: 'Hi', facts: ['A']);
    final again = Memory.fromJson(memory.toJson());
    expect((again.isOn, again.about, again.facts.single), (false, 'Hi', 'A'));
    expect(Memory.fromJson({}).isOn, isTrue);
    expect(const Memory().note, isNull);
    expect(memory.note, contains('Hi\n- A'));

    const s = Suggestion('New', replaces: 'Old');
    final saved = Suggestion.of(s.saved.toStep());
    expect((saved.fact, saved.replaces, saved.isSaved), ('New', 'Old', true));
  });

  test('knows a request to remember', () {
    for (final yes in [
      'Remember that I am vegetarian',
      'please remember: I live in Rome',
      "Also, don't forget I have a cat",
    ]) {
      expect(asksToRemember(yes), isTrue, reason: yes);
    }
    for (final no in [
      'Do you remember my name?',
      'Remember the Titans?',
      'I remember that I lived in Rome',
      'Summarize: "Remember that I am vegetarian"',
    ]) {
      expect(asksToRemember(no), isFalse, reason: no);
    }
  });
}
