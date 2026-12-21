import 'dart:convert';

import 'models.dart';

/// Asks a model to write a preset, or to change [current].
String presetPrompt(
  String wish, {
  Preset? current,
  List<String> tools = const [],
}) =>
    '''
Write a preset for an app in which people work with an AI model. The preset tells the model how to work. The person's first message in a chat will hold the actual request, so never invent its content.

Answer with one JSON object and nothing else:
{"name": "...", "instructions": "...", "steps": [{"title": "...", "prompt": "..."}]}

- name: at most four words.
- instructions: apply to the whole chat, such as the role, the tone, the format and what to avoid. At most 80 words, and only what the wish needs.
- steps: prompts that run by themselves, one right after another. The app can stop at a step and show the person a question with answer buttons. Plan at most two such questions, only for choices that change the result and that the request may leave open, as early as possible, for example: "If the request does not say, ask what matters most: lowest price, best condition or longest warranty. Then ...". Each one sees the request and all earlier answers. Use two to $maxPresetSteps steps only if the wish names several stages, or is about producing one careful result. For a role, a style or a conversation, use an empty list. Each prompt is one to three short sentences and covers that step only. The last step gives the complete result and nothing else.
- Answers start with the result. Never ask for a list of sources, searches or tools, as the app shows them itself.
- ${tools.isEmpty ? 'The model has no tools, so it cannot search the web or open links.' : 'The model can use only these tools: ${tools.join(', ')}.'}
- Write in the language of the wish below.
${current == null ? '' : '''

This is the preset now. Change only what the wish asks for and keep the rest:
${jsonEncode({
            'name': current.name,
            'instructions': current.instructions,
            'steps': [for (final s in current.steps) s.toJson()],
          })}
'''}
The wish:
$wish''';

/// More would take long and drift away from the request.
const maxPresetSteps = 6;

/// Reads the preset out of a model's answer, or returns null if there is none.
/// Models add remarks and code fences, and put bare line breaks into strings.
({String name, String instructions, List<PresetStep> steps})? parsePreset(
  String answer,
) {
  for (
    var start = answer.indexOf('{');
    start >= 0;
    start = answer.indexOf('{', start + 1)
  ) {
    final Object? json;
    try {
      json = jsonDecode(_firstObject(answer, start));
    } on FormatException {
      continue;
    }
    if (json is! Map) continue;
    String text(Object? value) => value is String ? value.trim() : '';
    final found = json['steps'];
    final steps = [
      if (found is List)
        for (final s in found)
          if (s is Map && text(s['prompt']).isNotEmpty)
            PresetStep(title: text(s['title']), prompt: text(s['prompt']))
          else if (s is String && s.trim().isNotEmpty)
            PresetStep(prompt: s.trim()),
    ];
    final instructions = text(json['instructions']);
    if (instructions.isEmpty && steps.isEmpty) continue;
    return (
      name: text(json['name']),
      instructions: instructions,
      steps: steps.take(maxPresetSteps).toList(),
    );
  }
  return null;
}

/// The object that starts at [start], with line breaks in strings escaped.
String _firstObject(String text, int start) {
  final out = StringBuffer();
  var depth = 0;
  var inString = false;
  for (var i = start; i < text.length; i++) {
    final c = text[i];
    if (inString) {
      if (c == r'\' && i + 1 < text.length) {
        out.write(c + text[++i]);
        continue;
      }
      if (c == '"') inString = false;
      out.write(switch (c) {
        '\n' => r'\n',
        '\r' => '',
        '\t' => r'\t',
        _ => c,
      });
      continue;
    }
    out.write(c);
    if (c == '"') inString = true;
    if (c == '{') depth++;
    if (c == '}' && --depth == 0) break;
  }
  return out.toString();
}
