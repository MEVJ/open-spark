import '../api/openai_client.dart';

/// Above this share of the model's context, the older part of a chat is
/// replaced by a summary.
const compactAt = 0.9;

/// Asks for the summary that takes the place of the messages before it.
const compactPrompt =
    'Summarize this chat, so that you can go on with it without seeing the '
    "messages above. Keep the person's goals and wishes, decisions, facts, "
    'names, numbers, links, code that is still needed, what the attached files '
    'and images say, and open questions. Leave out greetings and detours. Use '
    'at most 600 words and the language of the chat. Write only the summary.';

/// How the summary is given to the model.
String summaryNote(String summary) =>
    'Summary of the earlier part of this chat:\n\n$summary';

/// Roughly how many tokens a text takes. Chinese, Japanese and Korean need
/// about one for each character, most other text one for every four.
int estimateTokens(String text) {
  var wide = 0;
  for (final unit in text.codeUnits) {
    if (unit >= 0x2E80) wide++;
  }
  return wide + (text.length - wide + 3) ~/ 4;
}

/// Roughly how many tokens messages take. A picture is taken as a thousand.
int estimateMessages(Iterable<ApiMessage> messages) => messages.fold(
  0,
  (sum, m) =>
      sum +
      estimateTokens(m.text) +
      1000 * m.images.length +
      m.toolCalls.fold(0, (n, c) => n + estimateTokens(c.arguments)),
);

/// Cuts the middle out of the longest texts until all fit into [tokens]. With
/// [toolsOnly], the person's and the model's own words stay whole.
void shorten(List<ApiMessage> messages, int tokens, {bool toolsOnly = false}) {
  const shortest = 1000;
  while (estimateMessages(messages) > tokens) {
    var longest = -1;
    for (final (i, m) in messages.indexed) {
      if (toolsOnly && m.role != 'tool') continue;
      if (m.text.length > shortest &&
          (longest < 0 || m.text.length > messages[longest].text.length)) {
        longest = i;
      }
    }
    if (longest < 0) return;
    final m = messages[longest];
    final part = m.text.length ~/ 3;
    messages[longest] = ApiMessage(
      m.role,
      '${m.text.substring(0, part)}\n[Shortened to save room.]\n'
      '${m.text.substring(m.text.length - part)}',
      images: m.images,
      toolCalls: m.toolCalls,
      toolCallId: m.toolCallId,
    );
  }
}
