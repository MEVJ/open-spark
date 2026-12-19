enum Effort {
  auto('Default', 'Use the model\'s own setting'),
  off('Fast', 'Answer without thinking'),
  on('Thinking', 'Think before answering'),
  minimal('Minimal', 'Barely any thinking'),
  low('Low', 'Brief thinking'),
  medium('Medium', 'Balanced'),
  high('High', 'Longer thinking, for hard problems'),
  xhigh('Extra high', 'Even longer thinking'),
  max('Max', 'The most thinking');

  const Effort(this.label, this.description);
  final String label;
  final String description;

  static Effort parse(Object? name) => values.asNameMap()[name] ?? Effort.auto;
}

/// How a model's thinking can be controlled.
///
/// Sampling values are deliberately absent: vLLM already applies the ones in
/// the model's generation_config.json when a request leaves them out.
class ModelCard {
  const ModelCard({this.levels = const [], this.toggleKey});

  factory ModelCard.fromJson(Map<String, Object?> json) => ModelCard(
    levels: [
      for (final name in json['levels'] as List? ?? const [])
        ?Effort.values.asNameMap()[name],
    ],
    toggleKey: json['toggleKey'] as String?,
  );

  Map<String, Object?> toJson() => {
    'levels': [for (final level in levels) level.name],
    'toggleKey': toggleKey,
  };

  /// The `reasoning_effort` values that make a difference to this model.
  final List<Effort> levels;

  /// The chat template variable that switches thinking on or off.
  final String? toggleKey;

  /// The choices worth offering. Empty if thinking can't be controlled.
  List<Effort> get efforts => [
    if (levels.isNotEmpty || toggleKey != null) Effort.auto,
    if (toggleKey != null) Effort.off,
    if (toggleKey != null && levels.isEmpty) Effort.on,
    ...levels,
  ];

  /// Request fields for [effort]. An effort this model doesn't offer, perhaps
  /// left over from another model, sends nothing.
  Map<String, Object?> requestFields(Effort effort) {
    if (effort == Effort.auto || !efforts.contains(effort)) return const {};
    final key = toggleKey;
    return {
      // Not as a template variable: vLLM rejects those for Mistral models.
      if (levels.contains(effort)) 'reasoning_effort': effort.name,
      if (key != null) 'chat_template_kwargs': {key: effort != Effort.off},
    };
  }

  /// Works out the card by rendering the prompt with different settings. A
  /// setting that leaves the prompt unchanged has no effect on the model.
  ///
  /// [render] returns the prompt's tokens for the given template variables, or
  /// null if the server refuses them.
  static Future<ModelCard?> probe(
    Future<List<Object?>?> Function(Map<String, Object?> variables) render,
  ) async {
    // Some templates copy any value into the prompt. There, a level showing up
    // proves nothing, so only the standard ones are offered.
    final nonsense = await render({'reasoning_effort': 'nonsense'});

    // In order of preference: when two levels give the same prompt, the model
    // treats them alike and only the first is kept.
    final levelOf = <String, Effort>{};
    var answered = nonsense != null;
    Future<void> tryLevels(List<Effort> levels) async {
      for (final level in levels) {
        final tokens = await render({'reasoning_effort': level.name});
        // A model may refuse a level it doesn't know.
        if (tokens == null) continue;
        answered = true;
        levelOf.putIfAbsent(tokens.join(','), () => level);
      }
    }

    await tryLevels(const [Effort.low, Effort.high, Effort.medium]);
    if (nonsense == null || levelOf.containsKey(nonsense.join(','))) {
      await tryLevels(const [Effort.max, Effort.xhigh, Effort.minimal]);
    }
    final levels = [if (levelOf.length > 1) ...levelOf.values]
      ..sort((a, b) => a.index.compareTo(b.index));

    String? toggle;
    for (final key in const ['enable_thinking', 'thinking']) {
      final on = await render({key: true});
      answered |= on != null;
      final off = await render({key: false});
      if (on != null && off != null && on.join(',') != off.join(',')) {
        toggle = key;
        break;
      }
    }
    return answered ? ModelCard(levels: levels, toggleKey: toggle) : null;
  }

  /// A fallback for servers without vLLM's tokenize endpoint.
  factory ModelCard.fromName(String name) {
    final n = name.toLowerCase();
    if (n.contains('gpt-oss')) {
      return const ModelCard(levels: [Effort.low, Effort.medium, Effort.high]);
    }
    if (RegExp(r'qwen-?3(?!.*(coder|instruct|thinking))').hasMatch(n)) {
      return const ModelCard(toggleKey: 'enable_thinking');
    }
    if (RegExp(r'deepseek-v3\.[12]').hasMatch(n)) {
      return const ModelCard(toggleKey: 'thinking');
    }
    return const ModelCard();
  }
}
