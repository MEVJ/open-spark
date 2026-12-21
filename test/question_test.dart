import 'package:open_spark/src/data/models.dart';
import 'package:open_spark/src/data/question.dart';
import 'package:test/test.dart';

const _json =
    '{"question":"What matters most?","options":["Price","Condition","Other"]}';
const _block = '```question\n$_json\n```';

Message _reply(String text) => Message(isUser: false, text: text);
Message _user(String text, {String? step}) =>
    Message(isUser: true, text: text, step: step);

void main() {
  test('takes the question out of the answer', () {
    for (final text in [
      'Before I start:\n\n$_block',
      'Before I start:\n\n$_block\n',
      'Before I start:\n\n```question\n$_json```',
      'Before I start:\n\nquestion: $_json',
      'Before I start:\n\n$_json',
    ]) {
      final (:answer, :question) = splitQuestion(text);
      expect(answer, 'Before I start:', reason: text);
      expect(question?.text, 'What matters most?', reason: text);
      // The app adds its own field for other answers.
      expect(question?.options, ['Price', 'Condition']);
    }
  });

  test('hides a question while it is being written', () {
    for (var i = 'Hi\n\n```question'.length; i < 'Hi\n\n$_block'.length; i++) {
      expect(
        splitQuestion('Hi\n\n$_block'.substring(0, i)).answer,
        'Hi',
        reason: '$i',
      );
    }
  });

  test('leaves other text alone', () {
    for (final text in [
      'Good question! It is 42.',
      '```json\n{"question": "a"}\n```\nThat is the format.',
      '```question\n{"text":"no question here"}\n```',
      'question: how tall is it?',
      '{"question": "a"} is how it starts.',
    ]) {
      expect(splitQuestion(text).answer, text);
      expect(splitQuestion(text).question, isNull);
    }
  });

  test('knows whether a step still waits for its result', () {
    final messages = [_user('Buy a phone'), _user('Ask.', step: 'Step 1 of 2')];
    expect(isInStep(messages), isTrue);
    messages.add(_reply(_block));
    expect(questionOf(messages.last), isNotNull);
    expect(isInStep(messages), isTrue);
    messages.add(_user('Price'));
    expect(isInStep(messages), isTrue);
    messages.add(_reply('Price it is.'));
    expect(isInStep(messages), isFalse);
    expect(isInStep([_user('Hi'), _reply(_block)]), isFalse);
  });

  test('shows the model a form that the app can read', () {
    final example = RegExp(r'```question\n.*\n```')
        .firstMatch(questionHint)![0]!;
    expect(splitQuestion(example).question, isNotNull);
  });
}
