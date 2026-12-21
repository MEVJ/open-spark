import 'dart:convert';

import '../api/thinking.dart';
import 'memory.dart';
import 'models.dart';
import 'question.dart';

/// A web page that a tool gave the model.
class Source {
  const Source(this.url, this.title);

  final Uri url;
  final String title;

  String get site => url.host.replaceFirst(RegExp(r'^www\.'), '');
}

final _link = RegExp(r'''https?://[^\s<>"'`\\|{}^\[\]]+''');

final _sourcesHeading = RegExp(
  r'^[^\p{L}|\n]*(?:(?:key|main|web|all)\s+)?'
  r'(?:sources?|references?|citations?|works cited|bibliography|quellen|'
  r'fuentes|fonti|bronnen|参考|参考资料|来源|出典)'
  r'(?:\s+(?:used|consulted|checked|cited|and links|& links))?'
  r'[^\p{L}\p{N}\n:：]*(?:[:：][*_ \t]*(.*))?$',
  caseSensitive: false,
  unicode: true,
);
final _listItem = RegExp(r'^\s*(?:[-*+•|]|\d+[.)]|\[\d+\])');

/// Separates the lists of sources that a model wrote from its answer, as the
/// app shows them in a box of their own. [textToo] also takes lists without
/// links, which could otherwise be what the person asked for.
({String answer, String listed}) splitSources(
  String answer, {
  bool textToo = false,
}) {
  final kept = <String>[];
  final listed = <String>[];
  final lines = answer.split('\n');
  var isCode = false;
  for (var i = 0; i < lines.length; i++) {
    if (lines[i].trimLeft().startsWith('```')) isCode = !isCode;
    final heading = isCode ? null : _sourcesHeading.firstMatch(lines[i]);
    if (heading == null) {
      kept.add(lines[i]);
      continue;
    }
    final section = [if (heading[1]?.trim() case final t? when t != '') t];
    var end = i + 1;
    for (var next = end; next < lines.length; next++) {
      final line = lines[next];
      if (line.trim().isEmpty) continue;
      final belongs =
          _listItem.hasMatch(line) && !_rule.hasMatch(line) ||
          _link.hasMatch(line) ||
          line.startsWith('  ') && section.isNotEmpty;
      if (!belongs) break;
      section.add(line);
      end = next + 1;
    }
    if (section.isEmpty || !textToo && !section.any(_link.hasMatch)) {
      kept.add(lines[i]);
      continue;
    }
    listed.addAll(section);
    // The line above the heading goes with it.
    while (kept.isNotEmpty &&
        (kept.last.trim().isEmpty || _rule.hasMatch(kept.last))) {
      kept.removeLast();
    }
    kept.add('');
    i = end - 1;
  }
  final rest = kept.join('\n').trimRight();
  // Someone may have asked for nothing but sources.
  return listed.isEmpty || rest.trim().isEmpty
      ? (answer: answer, listed: '')
      : (answer: rest, listed: listed.join('\n'));
}

final _rule = RegExp(r'^\s*(?:[-*_] ?){3,}\s*$');

/// The answer without lists of sources and questions to the person.
({String answer, String listed}) answerOf(Message message) => splitSources(
  splitQuestion(splitMemory(splitThinking(message.text).answer).answer).answer,
  textToo: message.tools.any((t) => t.name != memoryStep),
);

/// The web pages behind a reply. Pages that the reply links to come first.
/// Tools answer in many ways: JSON with addresses, or text where an address has
/// its own line and the first line of the paragraph is the title.
///
/// For a report, [behind] holds the research. Only what it used counts then.
List<Source> sourcesOf(Message message, {List<Message>? behind, int max = 12}) {
  if (behind != null) {
    final used = <String, Source>{}, seen = <String, Source>{};
    for (final m in behind) {
      if (m.isUser) continue;
      final pages = sourcesOf(m, max: 100);
      final text = splitThinking(m.text).answer.toLowerCase();
      final cited = pages.where((s) => _names(text, s.url)).toList();
      final sites = {for (final s in cited) s.site};
      for (final s in pages) {
        seen.putIfAbsent(_key(s.url), () => s);
        // Some findings only name the site.
        if (cited.contains(s) ||
            !sites.contains(s.site) && _names(text, Uri(host: s.url.host))) {
          used.putIfAbsent(_key(s.url), () => s);
        }
      }
    }
    return (used.isEmpty ? seen : used).values.take(40).toList();
  }
  final found = <String, Source>{};
  void add(String address, String title) {
    final url = _parse(address);
    if (url == null) return;
    final known = found[_key(url)];
    if (known != null && known.title != known.site) return;
    final source = Source(url, _title(title));
    found[_key(url)] = source.title.isEmpty ? Source(url, source.site) : source;
  }

  for (final line in answerOf(message).listed.split('\n')) {
    final links = _link.allMatches(line).toList();
    final named = RegExp(r'\[([^\]]+)\]\(').firstMatch(line)?[1];
    final title = line
        .replaceAll(_link, '')
        .replaceAll(RegExp(r'[<>()|]'), ' ')
        .replaceFirst(RegExp(r'[\s:—–-]+$'), '');
    for (final m in links) {
      add(m[0]!, named ?? title);
    }
  }
  for (final step in message.tools) {
    final text = step.result.trim();
    if (text.startsWith('Error')) continue;
    if (text.startsWith('{') || text.startsWith('[')) {
      try {
        _walk(jsonDecode(text), add);
        continue;
      } on FormatException {
        // It only looked like JSON.
      }
    }
    var title = '';
    for (final raw in text.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty) {
        title = '';
        continue;
      }
      final match = _link.firstMatch(line);
      // Links within a sentence are not pages that were read.
      if (match != null && match.start <= 12 && line.length - match.end <= 2) {
        add(match[0]!, title);
      } else if (title.isEmpty) {
        title = line;
      }
    }
  }
  if (found.isEmpty) return const [];
  final cited = {
    for (final m in _link.allMatches(splitThinking(message.text).answer))
      if (_parse(m[0]!) case final url?) _key(url),
  };
  return [
    for (final MapEntry(:key, :value) in found.entries)
      if (cited.contains(key)) value,
    for (final MapEntry(:key, :value) in found.entries)
      if (!cited.contains(key)) value,
  ].take(max).toList();
}

/// Whether [text] has this address. Models often leave out the `https://`.
bool _names(String text, Uri url) {
  final host = url.host.replaceFirst(RegExp(r'^www\.'), '');
  final path = url.path.replaceFirst(RegExp(r'/$'), '');
  return RegExp(
    '(?<![a-z0-9-])${RegExp.escape('$host$path'.toLowerCase())}(?![a-z0-9_-])',
  ).hasMatch(text);
}

void _walk(Object? json, void Function(String url, String title) add) {
  if (json is List) {
    for (final item in json) {
      _walk(item, add);
    }
  } else if (json is Map) {
    final url = json['url'] ?? json['link'];
    if (url is String && url.startsWith('http')) {
      final title = json['title'] ?? json['name'];
      add(url, title is String ? title : '');
    }
    for (final value in json.values) {
      if (value is List || value is Map) _walk(value, add);
    }
  }
}

Uri? _parse(String text) {
  // A closing bracket or full stop belongs to the sentence.
  final url = Uri.tryParse(text.replaceFirst(RegExp(r'[).,;:!?]+$'), ''));
  return url == null || url.host.isEmpty ? null : url;
}

String _key(Uri url) =>
    '${url.host}${url.path.replaceFirst(RegExp(r'/$'), '')}?${url.query}';

String _title(String line) {
  final title = line
      .replaceFirst(RegExp(r'^(\d+[.)]|[-*#]+)\s*'), '')
      .replaceFirst(RegExp(r'^title:\s*', caseSensitive: false), '')
      .replaceAll(RegExp(r'[*_`]'), '')
      .trim();
  // Long lines and introductions are not titles.
  return title.length > 160 || title.endsWith(':') ? '' : title;
}
