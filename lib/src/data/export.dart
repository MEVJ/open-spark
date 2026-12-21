import 'models.dart';
import 'question.dart';
import 'sources.dart';

/// Writes a chat as Markdown: questions, answers and sources, without the
/// thinking and what tools were sent.
String chatToMarkdown(Chat chat, List<Message> messages) {
  final out = StringBuffer('# ${chat.title}\n');
  for (final m in messages) {
    if (m.step case final step?) {
      out.write('\n## $step\n');
      continue;
    }
    if (m.isUser) {
      out.write('\n## You\n');
      for (final a in m.attachments) {
        out.write('\n*Attached: ${a.name}*\n');
      }
      if (m.text.isNotEmpty) out.write('\n${m.text}\n');
      continue;
    }
    final (:answer, :listed) = answerOf(m);
    final text = [
      answer,
      ?questionOf(m)?.plain,
    ].where((t) => t.isNotEmpty).join('\n\n');
    if (text.isEmpty) continue;
    out.write('\n## Answer\n\n$text\n');
    final sources = sourcesOf(m);
    if (sources.isNotEmpty) {
      out.write('\nSources:\n\n');
      for (final s in sources) {
        out.write('- ${s.title}: <${s.url}>\n');
      }
    } else if (listed.isNotEmpty) {
      out.write('\nSources:\n\n$listed\n');
    }
  }
  return out.toString();
}

/// A file name that every system accepts.
String fileNameFor(String title) {
  final name = title
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
  return '${name.isEmpty ? 'Chat' : name}.md';
}
