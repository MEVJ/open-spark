import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

const _maxXml = 50 * 1024 * 1024;

/// The text of a Word document. A .docx file is a ZIP file with the text in
/// `word/document.xml`. Throws a [FormatException] for anything else.
String readDocx(Uint8List file) {
  final String xml;
  try {
    xml = utf8.decode(_unzip(file, 'word/document.xml'));
  } on RangeError {
    throw const FormatException('Damaged ZIP file');
  }
  final text = StringBuffer();
  var inText = false;
  var end = 0;
  for (final tag in _tag.allMatches(xml)) {
    if (inText) text.write(_unescape(xml.substring(end, tag.start)));
    end = tag.end;
    final closes = tag[1] == '/';
    final isEmpty = tag[3] == '/';
    switch (tag[2]) {
      case 't':
        inText = !closes && !isEmpty;
      case 'tab' when !closes:
        // Tab stops use the same name, but always have a position.
        if (!tag[0]!.contains(':pos=')) text.write('\t');
      case 'br' || 'cr' when !closes:
        text.write('\n');
      case 'p' when closes || isEmpty:
        text.write('\n');
    }
  }
  return text.toString();
}

final _tag = RegExp(r'<(/?)(?:[\w.-]+:)?([\w.-]+)(?:\s[^>]*?)?(/?)>');
final _entity = RegExp(r'&(?:#x([0-9a-fA-F]+)|#(\d+)|(\w+));');

String _unescape(String text) => text.replaceAllMapped(_entity, (match) {
  final code = match[1] != null
      ? int.tryParse(match[1]!, radix: 16)
      : int.tryParse(match[2] ?? '');
  if (code != null && code <= 0x10FFFF) return String.fromCharCode(code);
  return switch (match[3]) {
    'amp' => '&',
    'lt' => '<',
    'gt' => '>',
    'quot' => '"',
    'apos' => "'",
    _ => match[0]!,
  };
});

List<int> _unzip(Uint8List file, String name) {
  final data = ByteData.sublistView(file);
  int u16(int at) => data.getUint16(at, Endian.little);
  int u32(int at) => data.getUint32(at, Endian.little);

  // The list of files is found through a record at the end.
  var end = file.length - 22;
  while (end >= 0 && u32(end) != 0x06054b50) {
    end--;
  }
  if (end < 0) throw const FormatException('Not a ZIP file');
  var at = u32(end + 16);
  for (var left = u16(end + 10); left > 0; left--) {
    if (u32(at) != 0x02014b50) break;
    final nameEnd = at + 46 + u16(at + 28);
    final entry = utf8.decode(
      Uint8List.sublistView(file, at + 46, nameEnd),
      allowMalformed: true,
    );
    if (entry == name) {
      final header = u32(at + 42);
      final start = header + 30 + u16(header + 26) + u16(header + 28);
      final packed = Uint8List.sublistView(file, start, start + u32(at + 20));
      return switch (u16(at + 10)) {
        0 => packed,
        8 => _inflate(packed),
        _ => throw const FormatException('Unknown compression'),
      };
    }
    at = nameEnd + u16(at + 30) + u16(at + 32);
  }
  throw const FormatException('Not a Word document');
}

/// Stops early, because a small file can unpack to an enormous one.
List<int> _inflate(Uint8List packed) {
  final out = BytesBuilder(copy: false);
  final input = ZLibDecoder(raw: true)
      .startChunkedConversion(_LimitedSink(out));
  for (var i = 0; i < packed.length; i += 65536) {
    final end = i + 65536 < packed.length ? i + 65536 : packed.length;
    input.add(Uint8List.sublistView(packed, i, end));
  }
  input.close();
  return out.takeBytes();
}

class _LimitedSink extends ByteConversionSink {
  _LimitedSink(this.out);
  final BytesBuilder out;

  @override
  void add(List<int> chunk) {
    out.add(chunk);
    if (out.length > _maxXml) throw const FormatException('Too large');
  }

  @override
  void close() {}
}
