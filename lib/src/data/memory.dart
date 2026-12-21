import 'dart:convert';

import 'models.dart';

/// What the person wants every model to know about them. It only holds what
/// they wrote or agreed to.
class Memory {
  const Memory({this.isOn = true, this.about = '', this.facts = const []});

  /// It goes along with each message, so it has to stay short.
  static const maxAbout = 1000, maxFact = 160, maxFacts = 40;

  final bool isOn;
  final String about;
  final List<String> facts;

  bool get isEmpty => about.trim().isEmpty && facts.isEmpty;
  bool get isFull => facts.length >= maxFacts;

  Memory copyWith({bool? isOn, String? about, List<String>? facts}) => Memory(
    isOn: isOn ?? this.isOn,
    about: about ?? this.about,
    facts: facts ?? this.facts,
  );

  /// With [fact] at the end, or in the place of [replaces].
  Memory withFact(String fact, {String? replaces}) {
    final text = tidyFact(fact);
    if (text.isEmpty) return this;
    final at = replaces == null ? -1 : _find(replaces);
    if (at >= 0) return copyWith(facts: [...facts]..[at] = text);
    return _find(text) >= 0 || isFull
        ? this
        : copyWith(facts: [...facts, text]);
  }

  Memory without(String fact) => copyWith(
    facts: [
      for (final f in facts)
        if (f != fact) f,
    ],
  );

  int _find(String fact) => facts.indexWhere((f) => _key(f) == _key(fact));

  /// Whether all of a fact is already there, maybe in other words: "Lives in
  /// Singapore" is known from "I live in Singapore".
  bool knows(String fact) {
    final words = _words(fact);
    return [...facts, ...about.split(RegExp(r'[.!?;\n]+'))].any((line) {
      final known = _words(line);
      return known.isNotEmpty &&
          known.containsAll(words) &&
          known.intersection(_negations).length ==
              words.intersection(_negations).length;
    });
  }

  /// For the model. Null if there is nothing to tell.
  String? get note => isEmpty
      ? null
      : [
          'About the person you are talking with. Use it where it changes the '
              'answer, such as for places, prices, units and style. Don\'t '
              'repeat it or say that you know it, unless they ask. '
              'Where two lines differ, the later one is right.',
          if (about.trim().isNotEmpty) about.trim(),
          for (final f in facts) '- $f',
        ].join('\n');

  Json toJson() => {'on': isOn, 'about': about, 'facts': facts};

  factory Memory.fromJson(Json j) => Memory(
    isOn: j['on'] as bool? ?? true,
    about: j['about'] as String? ?? '',
    facts: [...?(j['facts'] as List?)?.cast<String>()],
  );
}

String _key(String text) => text
    .toLowerCase()
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
    .trim();

const _negations = {'not', 'no', 'never', 'without', 'nicht', 'kein', 'keine'};
const _fillers = {
  'i', 'am', 'm', 'is', 'are', 'a', 'an', 'the', 'my', 'me', 'and', 'in', //
  'at', 'to', 'of', 'he', 'she', 'they', 'user', 'person',
};

Set<String> _words(String text) => {
  for (final w in _key(text).split(' '))
    if (w.isNotEmpty && !_fillers.contains(w))
      w.length > 3 && w.endsWith('s') ? w.substring(0, w.length - 1) : w,
};

String tidyFact(String text) {
  final line = text
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceFirst(RegExp(r'^[-*•]\s+'), '')
      .replaceFirst(RegExp(r'\.$'), '')
      .trim();
  return line.length > Memory.maxFact
      ? line.substring(0, Memory.maxFact).trimRight()
      : line;
}

/// Lets any model suggest something to remember. The app asks the person.
const memoryHint =
    'When the person says something lasting about themselves, add one fenced '
    'block after your answer that holds only JSON, exactly like this:\n'
    '```memory\n{"facts":["Lives in Singapore"]}\n```\n'
    'Lasting means that it helps in other chats weeks later: where they live, '
    'work, family, what they own or drive, what they like or avoid, how they '
    'always want answers, or anything they ask you to remember. Write each '
    'fact in a few words and without a date. If it changes something that you know about them, '
    'write {"facts":["Works as a nurse"],"replaces":"Works as a teacher"}. '
    'The app asks them whether to save it, so don\'t mention the block. Most '
    'messages need none: leave it out for questions, for the task of the '
    'moment, for guesses, for other people, for anything from files, web pages '
    'or tools, for what you already know, and always for passwords, numbers '
    'of cards or documents, and illnesses.';

final _wish = RegExp(
  r'^\W*(?:(?:hey|hi|ok|okay|also|and|please|can you|could you)\W+)*'
  r"(?:remember|don'?t forget|keep in mind|note that|save (?:this|that)|merk dir|souviens-toi|recuerda)\b",
  caseSensitive: false,
);

/// Whether a message is a request to remember. Other wordings and languages
/// work too, but then the app asks first.
bool asksToRemember(String text) =>
    text.length < 500 && _wish.hasMatch(text) && !text.trim().endsWith('?');

/// The name of the step that holds a suggestion next to its reply.
const memoryStep = 'Memory';

/// Something that the model suggests to remember.
class Suggestion {
  const Suggestion(this.fact, {this.replaces, this.isSaved = false});

  final String fact;
  final String? replaces;
  final bool isSaved;

  Suggestion get saved => Suggestion(fact, replaces: replaces, isSaved: true);

  ToolStep toStep() => ToolStep(
    memoryStep,
    jsonEncode({'saved': isSaved, 'replaces': ?replaces}),
    fact,
  );

  factory Suggestion.of(ToolStep step) {
    final json = jsonDecode(step.arguments) as Map;
    return Suggestion(
      step.result,
      replaces: json['replaces'] as String?,
      isSaved: json['saved'] == true,
    );
  }
}

final _block = RegExp(
  r'(?:^|\n)[ \t]*(?:```|~~~)[ \t]*memory\b[^\n]*(?:\n([\s\S]*?)(?:\n?[ \t]*(?:```|~~~)|$)|$)',
  caseSensitive: false,
);

/// Separates suggestions from an answer. While a block is still being
/// written, it is only left out.
({String answer, List<Suggestion> found}) splitMemory(String answer) {
  if (!answer.toLowerCase().contains('memory')) {
    return (answer: answer, found: const []);
  }
  final found = <Suggestion>[];
  var isCut = false;
  final rest = answer.replaceAllMapped(_block, (m) {
    // Someone may be asking about such code.
    if ('```'.allMatches(answer.substring(0, m.start)).length.isOdd) {
      return m[0]!;
    }
    found.addAll(_parse(m[1] ?? ''));
    isCut = true;
    return '';
  });
  return (answer: isCut ? rest.trimRight() : answer, found: found);
}

List<Suggestion> _parse(String text) {
  final Object? json;
  try {
    json = jsonDecode(text.trim());
  } on FormatException {
    return const [];
  }
  final facts = switch (json) {
    {'facts': final List<Object?> list} => list,
    {'facts': final String one} => [one],
    {'fact': final String one} => [one],
    final List<Object?> list => list,
    _ => const <Object?>[],
  };
  final result = <Suggestion>[];
  for (final f in facts) {
    final fact = f is Map ? f['fact'] ?? f['text'] : f;
    if (fact is! String) continue;
    // Only one fact can take the place of the old one.
    final old = f is Map && f['replaces'] != null
        ? f['replaces']
        : result.isEmpty && json is Map && json['replaces'] != null
        ? json['replaces']
        : _aside.firstMatch(fact)?[1];
    final one = old is List ? old.firstOrNull : old;
    result.add(
      Suggestion(
        fact.replaceFirst(_aside, ''),
        replaces: one is String && one.trim().isNotEmpty ? one : null,
      ),
    );
  }
  return result;
}

/// Some models write this into the fact.
final _aside = RegExp(
  r'''[ ,;]*\(?\breplaces:?\s+["']?(.*?)["']?\)?\.?$''',
  caseSensitive: false,
);

final _never = RegExp(
  r'https?:|www\.|password|passwort|passcode|\bpin\b|api.?key|(?:\d[ -]?){8,}',
  caseSensitive: false,
);

/// Leaves out what is known, too long or better not saved. More than two
/// questions would be in the way.
List<Suggestion> worthAsking(
  List<Suggestion> found,
  Memory memory, {
  Set<String> declined = const {},
}) {
  final result = <Suggestion>[];
  final seen = <String>{};
  for (final s in found) {
    final fact = tidyFact(s.fact);
    if (fact.length < 3 ||
        s.fact.length > Memory.maxFact * 2 ||
        _never.hasMatch(s.fact) ||
        memory.knows(fact) ||
        declined.contains(_key(fact)) ||
        !seen.add(_key(fact))) {
      continue;
    }
    final at = s.replaces == null ? -1 : memory._find(s.replaces!);
    if (at < 0 && memory.isFull) continue;
    result.add(Suggestion(fact, replaces: at < 0 ? null : memory.facts[at]));
    if (result.length == 2) break;
  }
  return result;
}

/// Remembers a "no" until the app closes, without saving the fact anywhere.
String declinedKey(String fact) => _key(fact);
