import 'dart:convert';

import '../api/thinking.dart';
import 'models.dart';

/// A web page that a tool gave the model.
class Source {
  const Source(this.url, this.title);

  final Uri url;
  final String title;

  String get site => url.host.replaceFirst(RegExp(r'^www\.'), '');
}

final _link = RegExp(r'''https?://[^\s<>"'`\\|{}^\[\]]+''');

/// The web pages behind a reply. Pages that the reply links to come first.
/// Tools answer in many ways: JSON with addresses, or text where an address has
/// its own line and the first line of the paragraph is the title.
List<Source> sourcesOf(Message message, {int max = 12}) {
  final found = <String, Source>{};
  void add(String address, String title) {
    final url = _parse(address);
    if (url == null) return;
    final known = found[_key(url)];
    if (known != null && known.title != known.site) return;
    final source = Source(url, _title(title));
    found[_key(url)] = source.title.isEmpty ? Source(url, source.site) : source;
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
