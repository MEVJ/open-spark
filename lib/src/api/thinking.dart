/// Separates a model's thinking from its answer.
///
/// Servers with a reasoning parser send thinking in its own field. Without
/// one it arrives inside the text as `<think>...</think>`. This runs on all
/// the text so far, so tags split across chunks need no special handling.
({String thinking, String answer}) splitThinking(String raw) {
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
