import 'dart:io';
import 'dart:typed_data';

import 'package:spark_chat/src/data/docx.dart';
import 'package:test/test.dart';

void main() {
  final sample = File('test/fixtures/sample.docx').readAsBytesSync();

  test('reads text, tabs, line breaks and special characters', () {
    expect(readDocx(sample), 'Plan & budget\nCafé \t€5 < 6\nNext line\n\n');
  });

  test('refuses files that are not Word documents', () {
    expect(() => readDocx(Uint8List(100)), throwsFormatException);
    expect(() => readDocx(Uint8List(0)), throwsFormatException);
    final cut = Uint8List.fromList(sample)..fillRange(0, 200, 0xFF);
    expect(() => readDocx(cut), throwsFormatException);
  });
}
