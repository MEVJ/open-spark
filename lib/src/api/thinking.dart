/// Separates a model's thinking from its answer.
///
/// Servers with a reasoning parser send thinking in its own field. Without
/// one it arrives inside the text as `<think>...</think>`. This runs on all
/// the text so far, so tags split across chunks need no special handling.
///
/// Tool calls written into the text are left out of the answer.
({String thinking, String answer}) splitThinking(String raw) {
  final parts = _split(raw);
  return (thinking: parts.thinking, answer: _withoutToolCalls(parts.answer));
}

/// How models write tool calls. The server normally turns this into data, but
/// not if it offered no tools or doesn't know the model's way.
final _toolCall = RegExp(
  r'<tool_call>\s*(?:[{<][\s\S]*?)?(?:</tool_call>|$)'
  r'|<function=[^>\n]*>[\s\S]*?(?:</function>|$)',
);

/// Whether a model wrote a tool call into its answer.
bool writesToolCall(String raw) {
  final answer = _split(raw).answer;
  return _withoutToolCalls(answer) != answer;
}

String _withoutToolCalls(String text) {
  if (!text.contains('<tool_call>') && !text.contains('<function=')) {
    return text;
  }
  return text.replaceAllMapped(_toolCall, (m) {
    final before = text.substring(0, m.start);
    // Someone may be asking how such calls look.
    final isCode =
        before.endsWith('`') || '```'.allMatches(before).length.isOdd;
    return isCode ? m[0]! : '';
  }).trimRight();
}

({String thinking, String answer}) _split(String raw) {
  const open = '<think>';
  const close = '</think>';
  final text = raw.trimLeft();

  if (text.startsWith(open)) {
    final end = text.indexOf(close);
    if (end < 0) {
      return (thinking: text.substring(open.length).trim(), answer: '');
    }
    return (
      thinking: text.substring(open.length, end).trim(),
      answer: text.substring(end + close.length).trimLeft(),
    );
  }
  // The opening tag is still arriving; don't flash it on screen.
  if (text.isNotEmpty && open.startsWith(text)) {
    return (thinking: '', answer: '');
  }
  // Some chat templates put the opening tag in the prompt, so only the
  // closing one is sent. Requiring its own line avoids matching prose.
  final bare = RegExp(r'^[ \t]*</think>[ \t]*$', multiLine: true);
  final match = bare.firstMatch(text);
  if (match != null) {
    return (
      thinking: text.substring(0, match.start).trim(),
      answer: text.substring(match.end).trimLeft(),
    );
  }
  return (thinking: '', answer: raw);
}
