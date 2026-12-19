import 'dart:convert';

import 'calculator.dart';

/// Something the model can ask the app to do. Tools run on the device and
/// must not use the network.
class Tool {
  const Tool({
    required this.name,
    required this.label,
    required this.description,
    required this.parameters,
    required this.run,
  });

  final String name;

  /// What the user sees.
  final String label;

  /// What the model sees.
  final String description;

  /// JSON Schema properties. All of them are required.
  final Map<String, Object?> parameters;
  final String Function(Map<String, Object?> arguments) run;

  Map<String, Object?> toJson() => {
    'type': 'function',
    'function': {
      'name': name,
      'description': description,
      'parameters': {
        'type': 'object',
        'properties': parameters,
        'required': [...parameters.keys],
      },
    },
  };
}

final builtInTools = <Tool>[
  Tool(
    name: 'calculator',
    label: 'Calculator',
    description:
        'Evaluates an arithmetic expression exactly. Supports + - * / % ^, '
        'parentheses, pi, e, sqrt, abs, ln, log, sin, cos, tan (radians), '
        'round, floor and ceil.',
    parameters: const {
      'expression': {
        'type': 'string',
        'description': 'For example (2 + 3) * sqrt(16)',
      },
    },
    run: (arguments) {
      final value = calculate('${arguments['expression'] ?? ''}');
      return value == value.roundToDouble() && value.abs() < 1e15
          ? value.toInt().toString()
          : value.toString();
    },
  ),
  Tool(
    name: 'current_time',
    label: 'Date and time',
    description: "Returns the user's current local date, weekday and time.",
    parameters: const {},
    run: (_) {
      const days = [
        'Monday', 'Tuesday', 'Wednesday', 'Thursday', //
        'Friday', 'Saturday', 'Sunday',
      ];
      final now = DateTime.now();
      final offset = now.timeZoneOffset;
      String two(int n) => n.abs().toString().padLeft(2, '0');
      return '${days[now.weekday - 1]} ${now.year}-${two(now.month)}-'
          '${two(now.day)} ${two(now.hour)}:${two(now.minute)} '
          'UTC${offset.isNegative ? '-' : '+'}${two(offset.inHours)}:'
          '${two(offset.inMinutes.remainder(60))}';
    },
  ),
];

/// Runs a call from the model. Failures come back as text, so the model can
/// correct itself.
String runTool(String name, String arguments) {
  final tool = builtInTools.where((t) => t.name == name).firstOrNull;
  if (tool == null) return 'Error: there is no tool called "$name".';
  try {
    final json = arguments.trim().isEmpty ? const {} : jsonDecode(arguments);
    if (json is! Map) return 'Error: arguments must be a JSON object.';
    return tool.run(json.cast());
  } on FormatException catch (e) {
    return 'Error: ${e.message}';
  }
}
