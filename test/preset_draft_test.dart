import 'package:open_spark/src/data/models.dart';
import 'package:open_spark/src/data/preset_draft.dart';
import 'package:test/test.dart';

void main() {
  test('reads a preset between remarks, with bare line breaks', () {
    final preset = parsePreset('''
Here is {your} preset:
```json
{"name": "Blog post", "instructions": "Be brief.
Use \\"plain\\" words {always}.", "steps": [
  {"title": "Plan", "prompt": "List the points."},
  {"title": "", "prompt": " "},
  "Write it."
]}
```
Tell me {"what": "to change"}.''')!;
    expect(preset.name, 'Blog post');
    expect(preset.instructions, 'Be brief.\nUse "plain" words {always}.');
    expect(
      [for (final s in preset.steps) '${s.title}|${s.prompt}'],
      ['Plan|List the points.', '|Write it.'],
    );
  });

  test('gives up without a preset', () {
    expect(parsePreset(''), isNull);
    expect(parsePreset("I can't do that."), isNull);
    expect(parsePreset('{"name": "Only a name"}'), isNull);
    expect(parsePreset('{"name": "Cut off", "instructions": "Be'), isNull);
  });

  test('limits the steps', () {
    final steps = List.filled(20, '"Again"').join(',');
    expect(parsePreset('{"steps": [$steps]}')!.steps, hasLength(6));
  });

  test('saves steps, and reads presets saved before there were any', () {
    const preset = Preset(
      id: 'a',
      name: 'A',
      steps: [PresetStep(title: 'One', prompt: 'Do it')],
    );
    final copy = Preset.fromJson(preset.toJson());
    expect(copy.steps.single.title, 'One');
    expect(copy.steps.single.prompt, 'Do it');
    expect(Preset.fromJson({'id': 'a', 'name': 'A'}).steps, isEmpty);
  });

  test('a change sends the preset as it is now', () {
    const current = Preset(id: 'a', name: 'Letters', instructions: 'Polite');
    final prompt = presetPrompt('Shorter', current: current, tools: ['News']);
    expect(prompt, allOf(contains('"Letters"'), contains('News')));
  });

  test('lowers a temperature that would give nonsense', () {
    double? read(Object? value) =>
        Preset.fromJson({'id': 'a', 'name': 'A', 'temperature': value})
            .temperature;
    expect(read(2), maxTemperature);
    expect(read(0.7), 0.7);
    expect(read(null), isNull);
  });
}
