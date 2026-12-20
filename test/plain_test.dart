import 'package:open_spark/src/data/plain.dart';
import 'package:test/test.dart';

void main() {
  test('shows everything a tool is sent without JSON', () {
    expect(
      plainArguments({
        'query': 'cats and "dogs"',
        'maxResults': 5,
        'safe_search': true,
        'sites': ['a.example', 'b.example'],
        'places': ['Paris, France', 'Rome'],
        'filter': {'from-date': '2026-12-01', 'tags': <String>[]},
        'page': null,
        'note': '',
      }),
      [
        ('Query', 'cats and "dogs"'),
        ('Max results', '5'),
        ('Safe search', 'Yes'),
        ('Sites', 'a.example, b.example'),
        ('Places', 'Paris, France\nRome'),
        ('Filter', 'From date: 2026-12-01\nTags: None'),
        ('Page', 'None'),
        ('Note', 'Empty'),
      ],
    );
  });
}
