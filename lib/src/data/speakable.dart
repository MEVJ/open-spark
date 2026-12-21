import 'cards.dart';
import 'passages.dart';

/// Turns a reply into text that sounds right when read aloud, in parts that
/// every speech engine accepts. Code, tables and cards are left out.
List<String> speakable(String markdown) {
  final lines = <String>[];
  String? fence;
  for (final raw in fenceCards(markdown).split('\n')) {
    var line = raw.trim();
    final mark = RegExp(r'^(`{3,}|~{3,})').firstMatch(line)?[1];
    if (fence != null) {
      if (mark != null && mark.startsWith(fence)) fence = null;
      continue;
    }
    if (mark != null) {
      fence = mark;
      continue;
    }
    if (line.startsWith('|') || RegExp(r'^([-*_] ?){3,}$').hasMatch(line)) {
      continue;
    }
    final isItem = RegExp(r'^(#{1,6}|[-*+]|\d+[.)])\s').hasMatch(line);
    line = line
        .replaceFirst(RegExp(r'^(>\s*)+'), '')
        .replaceFirst(RegExp(r'^#{1,6}\s+'), '')
        .replaceFirst(RegExp(r'^[-*+]\s+(\[[ xX]\]\s+)?'), '')
        .replaceAllMapped(
          RegExp(r'!?\[([^\]]*)\]\([^)\s]*(\s"[^"]*")?\)'),
          (m) => m[1]!,
        )
        .replaceAll(RegExp(r'\[\d+\]'), '')
        .replaceAll(RegExp(r'<?https?://[^\s>]+>?'), '')
        .replaceAllMapped(RegExp(r'(\*\*|__|~~|`)(.+?)\1'), (m) => m[2]!)
        .replaceAllMapped(
          RegExp(r'(?<![\w*])[*_](?! )([^*_]+)(?<! )[*_](?![\w*])'),
          (m) => m[1]!,
        )
        .replaceAll(RegExp(r'\s{2,}'), ' ')
        .trim();
    // Without a full stop, a list would be read as one long sentence.
    if (isItem && RegExp(r'[\p{L}\p{N})]$', unicode: true).hasMatch(line)) {
      line = '$line.';
    }
    lines.add(line);
  }
  final text = lines.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  return text.isEmpty ? const [] : splitPassages(text, length: 3000);
}
