import 'package:spark_chat/src/api/model_card.dart';
import 'package:spark_chat/src/api/thinking.dart';
import 'package:test/test.dart';

void main() {
  group('splitThinking', () {
    test('separates tagged thinking', () {
      final r = splitThinking('<think>\nhmm\n</think>\n\nHi');
      expect((r.thinking, r.answer), ('hmm', 'Hi'));
    });
    test('shows thinking while it is still streaming', () {
      final r = splitThinking('<think>hm');
      expect((r.thinking, r.answer), ('hm', ''));
      expect(splitThinking('<thi').answer, '');
    });
    test('handles a missing opening tag', () {
      final r = splitThinking('hmm\n</think>\n\nHi');
      expect((r.thinking, r.answer), ('hmm', 'Hi'));
    });
    test('leaves ordinary text alone', () {
      const text = 'Models emit </think> when done. 1 < 2';
      expect(splitThinking(text).answer, text);
    });
  });

  group('ModelCard', () {
    Future<ModelCard?> probe(String? usedKey) => ModelCard.probe(
      (v) async => [1, 2, if (v.containsKey(usedKey)) v[usedKey]],
    );

    test('finds an on/off switch', () async {
      final card = (await probe('enable_thinking'))!;
      expect(card.efforts, [Effort.auto, Effort.off, Effort.on]);
      expect(card.requestFields(Effort.off), {
        'chat_template_kwargs': {'enable_thinking': false},
      });
      expect(card.requestFields(Effort.high), isEmpty);
    });
    test('finds effort levels', () async {
      final card = (await probe('reasoning_effort'))!;
      expect(card.efforts.last, Effort.high);
      expect(card.levels, [Effort.low, Effort.medium, Effort.high]);
      expect(card.requestFields(Effort.high), {'reasoning_effort': 'high'});
    });
    test('hides a level that changes nothing or is refused', () async {
      for (final medium in [
        [2],
        null,
      ]) {
        final card = (await ModelCard.probe(
          (v) async => switch (v['reasoning_effort']) {
            'low' => [1],
            'medium' => medium,
            _ => [2],
          },
        ))!;
        expect(card.efforts, [Effort.auto, Effort.low, Effort.high]);
      }
    });
    test('finds the extra levels a strict model accepts', () async {
      Future<List<Effort>> levels(Map<String, int> accepted) async =>
          (await ModelCard.probe((v) async {
            final token = accepted[v['reasoning_effort']];
            return token == null ? null : [token];
          }))!.levels;
      expect(await levels({'low': 1, 'high': 2, 'xhigh': 3}), [
        Effort.low,
        Effort.high,
        Effort.xhigh,
      ]);
      expect(await levels({'low': 1, 'high': 2, 'max': 3}), [
        Effort.low,
        Effort.high,
        Effort.max,
      ]);
    });
    test('survives saving', () {
      const card = ModelCard(levels: [Effort.low, Effort.max], toggleKey: 'k');
      final copy = ModelCard.fromJson(card.toJson());
      expect(copy.efforts, card.efforts);
      expect(copy.toggleKey, 'k');
    });
    test('combines levels with a switch', () {
      const card = ModelCard(
        levels: [Effort.low, Effort.high],
        toggleKey: 'enable_thinking',
      );
      expect(card.efforts, [Effort.auto, Effort.off, Effort.low, Effort.high]);
      expect(card.requestFields(Effort.off), {
        'chat_template_kwargs': {'enable_thinking': false},
      });
      expect(card.requestFields(Effort.low), {
        'reasoning_effort': 'low',
        'chat_template_kwargs': {'enable_thinking': true},
      });
      expect(card.requestFields(Effort.medium), isEmpty);
    });
    test('offers nothing for a plain model', () async {
      expect((await probe('unused'))!.efforts, isEmpty);
    });
    test('falls back to the name without the endpoint', () async {
      expect(await ModelCard.probe((_) async => null), isNull);
      expect(ModelCard.fromName('openai/gpt-oss-120b').levels, hasLength(3));
      expect(ModelCard.fromName('Qwen/Qwen3-8B').toggleKey, 'enable_thinking');
      expect(ModelCard.fromName('Qwen3-Coder-30B').efforts, isEmpty);
      expect(ModelCard.fromName('llama-3').efforts, isEmpty);
    });
  });
}
