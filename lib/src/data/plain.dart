/// What a tool is sent, as names and values that can be read without knowing
/// JSON. Nothing is left out, so the user can judge all of it.
List<(String name, String value)> plainArguments(Map arguments) => [
  for (final MapEntry(:key, :value) in arguments.entries)
    (_name('$key'), _value(value)),
];

/// `maxResults` and `max_results` become "Max results".
String _name(String key) {
  final words = key
      .replaceAllMapped(
        RegExp('([a-z0-9])([A-Z])'),
        (m) => '${m[1]} ${m[2]!.toLowerCase()}',
      )
      .replaceAll(RegExp(r'[_\-\s]+'), ' ')
      .trim();
  return words.isEmpty ? key : words[0].toUpperCase() + words.substring(1);
}

String _value(Object? value) => switch (value) {
  null => 'None',
  true => 'Yes',
  false => 'No',
  '' => 'Empty',
  [] => 'None',
  final List list => list.map(_value).join(list.any(_isLong) ? '\n' : ', '),
  final Map map when map.isEmpty => 'None',
  final Map map => [
    for (final (name, value) in plainArguments(map)) '$name: $value',
  ].join('\n'),
  _ => '$value',
};

bool _isLong(Object? value) =>
    value is Map || value is List || '$value'.contains(RegExp('[,\n]'));
