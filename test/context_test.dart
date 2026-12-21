import 'package:open_spark/src/api/openai_client.dart';
import 'package:open_spark/src/data/context.dart';
import 'package:test/test.dart';

void main() {
  test('estimates tokens, also without spaces between words', () {
    expect(estimateTokens(''), 0);
    expect(estimateTokens('a' * 400), 100);
    expect(estimateTokens('猫' * 100), 100);
    expect(
      estimateMessages([
        const ApiMessage('user', '', images: ['x']),
      ]),
      1000,
    );
  });

  test('shortens the longest texts first and keeps both ends', () {
    final messages = [
      const ApiMessage('user', 'What does it say?'),
      ApiMessage('tool', 'START${'a' * 40000}END', toolCallId: '1'),
      ApiMessage('tool', 'b' * 3000, toolCallId: '2'),
    ];
    shorten(messages, 4000, toolsOnly: true);
    expect(estimateMessages(messages), lessThanOrEqualTo(4000));
    expect(messages[0].text, 'What does it say?');
    expect(messages[1].text, allOf(startsWith('START'), endsWith('END')));
    expect(messages[1].toolCallId, '1');
    expect(messages[2].text, hasLength(3000));
  });

  test('stops when nothing more can be cut', () {
    final messages = [ApiMessage('user', 'a' * 9000)];
    shorten(messages, 10, toolsOnly: true);
    expect(messages.single.text, hasLength(9000));
    shorten(messages, 10);
    expect(messages.single.text.length, lessThan(1100));
  });
}
