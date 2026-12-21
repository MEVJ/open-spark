import 'package:open_spark/src/api/thinking.dart';
import 'package:test/test.dart';

void main() {
  const call =
      '<tool_call>\n<function=read_page>\n<parameter=url>\n'
      'https://a.example\n</parameter>\n</function>\n</tool_call>';

  test('leaves tool calls out of the answer', () {
    expect(splitThinking('Let me look.$call$call').answer, 'Let me look.');
    expect(splitThinking('One.\n$call\nTwo.').answer, 'One.\n\nTwo.');
    expect(
      splitThinking('<tool_call>{"name": "a", "arguments": {}}').answer,
      '',
    );
    expect(splitThinking('Hi <function=a>{"b": 1}</function>').answer, 'Hi');
    expect(splitThinking('<think>Hm</think>$call').thinking, 'Hm');
    expect(writesToolCall('Let me look.$call'), isTrue);
  });

  test('keeps tool calls that are the subject', () {
    for (final text in [
      'Qwen starts with the <tool_call> tag and a line.',
      'It looks like this:\n```xml\n$call\n```\nThat is all.',
      'Use `<function=name>` first.',
      'No tools here.',
    ]) {
      expect(splitThinking(text).answer, text);
      expect(writesToolCall(text), isFalse);
    }
  });
}
