import 'dart:convert';

import '../api/thinking.dart';
import 'models.dart';

/// Something that the model wants to know before it goes on.
class Question {
  const Question(this.text, this.options);

  final String text;
  final List<String> options;

  /// For places without buttons, such as a shared chat.
  String get plain => [text, for (final o in options) '- $o'].join('\n');
}

/// Lets any model ask with buttons, also those that can't call tools.
const questionHint =
    'When you cannot give a good answer without a choice or a fact that only '
    'the person knows, ask for it: end your reply with one fenced block that '
    'holds only JSON, exactly like this:\n'
    '```question\n{"question":"...","options":["...","..."]}\n```\n'
    'The app shows the options as buttons and adds a field for any other '
    'answer. Ask one short question with two to four short options, write '
    "nothing after the block, and wait. Don't ask when a sensible assumption "
    'works, when the answer is already in the chat, or to offer more help.';

/// What the app sends when the person has no preference.
const decideForMe = 'Decide for me.';

/// More would feel like a form.
const maxQuestionsPerStep = 3;

final _block = RegExp(
  r'(?:^|\n)[ \t]*(?:```|~~~)[ \t]*question\b[^\n]*(?:\n([\s\S]*?)(?:\n?[ \t]*(?:```|~~~)|$)|$)'
  // Models sometimes forget the code block.
  r'|(?:^|\n)[ \t]*(?:question:[ \t]*)?(\{\s*"question"\s*:[^}]*(?:\}\s*)?$)',
  caseSensitive: false,
);

/// Separates a question to the person from the rest of an answer. While the
/// block is still being written, it is only left out.
({String answer, Question? question}) splitQuestion(String answer) {
  if (!answer.toLowerCase().contains('question')) {
    return (answer: answer, question: null);
  }
  Question? question;
  var isCut = false;
  final rest = answer.replaceAllMapped(_block, (m) {
    final json = m[1] ?? m[2] ?? '';
    // Someone may be asking about such code.
    final before = answer.substring(0, m.start);
    if ('```'.allMatches(before).length.isOdd) return m[0]!;
    final found = _parse(json);
    if (found == null && json.trimRight().endsWith('}')) return m[0]!;
    question ??= found;
    isCut = true;
    return '';
  });
  return isCut
      ? (answer: rest.trimRight(), question: question)
      : (answer: answer, question: null);
}

Question? _parse(String text) {
  final Object? json;
  try {
    json = jsonDecode(text.trim());
  } on FormatException {
    return null;
  }
  if (json is! Map) return null;
  final question = json['question'];
  if (question is! String || question.trim().isEmpty) return null;
  final options = json['options'];
  return Question(
    question.trim(),
    [
      if (options is List)
        for (final o in {
          for (final o in options)
            (o is Map ? o['label'] ?? o['title'] ?? '' : o ?? '')
                .toString()
                .trim(),
        })
          // The app has its own field for these.
          if (o.isNotEmpty && !_other.hasMatch(o)) o,
    ].take(5).toList(),
  );
}

final _other = RegExp(
  r'^(?:other|others|something else|type something.*|other \(.*\))[.…:]*$',
  caseSensitive: false,
);

/// What a finished reply asks, if anything.
Question? questionOf(Message message) => message.isUser || message.error != null
    ? null
    : splitQuestion(splitThinking(message.text).answer).question;

/// Whether the last step of a preset is still being worked out: since it
/// began, the model has only asked.
bool isInStep(List<Message> messages) {
  final start = messages.lastIndexWhere((m) => m.step != null);
  return start >= 0 &&
      messages.skip(start + 1).every((m) => m.isUser || questionOf(m) != null);
}
