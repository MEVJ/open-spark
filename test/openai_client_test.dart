import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:spark_chat/src/api/openai_client.dart';

/// These run against a real local HTTP server, so chunking, aborts and status
/// codes behave as they do on a network.
void main() {
  late HttpServer server;
  late OpenAiClient client;
  late Future<void> Function(HttpRequest) handler;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) => handler(request));
    client = OpenAiClient(
      ServerConfig(
        baseUrl: ServerConfig.parseBaseUrl('127.0.0.1:${server.port}'),
        apiKey: 'secret',
      ),
    );
  });

  tearDown(() async {
    client.close();
    await server.close(force: true);
  });

  String chunk(Map<String, Object?> delta, [String? finish]) =>
      'data: ${jsonEncode({
        'choices': [
          {'delta': delta, 'finish_reason': finish},
        ],
      })}\n\n';

  Stream<ChatDelta> chat({CancelToken? cancel, ChatOptions? options}) =>
      client.streamChat(
        model: 'm',
        messages: const [ApiMessage('user', 'hi')],
        options: options ?? const ChatOptions(),
        cancel: cancel,
      );

  group('parseBaseUrl', () {
    test('fills in the scheme and /v1', () {
      String parse(String s) => ServerConfig.parseBaseUrl(s).toString();
      expect(parse('100.64.0.1:8000'), 'http://100.64.0.1:8000/v1');
      expect(parse(' http://spark:8000/ '), 'http://spark:8000/v1');
      expect(parse('https://host/v1/'), 'https://host/v1');
      expect(parse('https://host/api/v1'), 'https://host/api/v1');
    });

    test('rejects unusable input', () {
      for (final bad in ['', '   ', 'ftp://host', 'http://']) {
        expect(
          () => ServerConfig.parseBaseUrl(bad),
          throwsFormatException,
          reason: bad,
        );
      }
    });
  });

  test('lists models with the key and vLLM context length', () async {
    handler = (request) async {
      expect(request.uri.path, '/v1/models');
      expect(request.headers.value('authorization'), 'Bearer secret');
      request.response.write(
        '{"data":[{"id":"qwen","max_model_len":32768},{"id":"other"}]}',
      );
      await request.response.close();
    };
    final models = await client.listModels();
    expect(models.map((m) => m.id), ['qwen', 'other']);
    expect(models.first.contextLength, 32768);
    expect(models.last.contextLength, isNull);
  });

  test('shows the real model behind an alias, but not a local path', () {
    String name(String id, String? root) =>
        RemoteModel(id, root: root).displayName;
    expect(name('qwen', 'org/Qwen4-35B'), 'Qwen4-35B');
    expect(name('nano', '/model'), 'nano');
    expect(name('Qwen/Qwen3-8B', null), 'Qwen3-8B');
  });

  test('shortens a model name to its size', () {
    String name(String id) => RemoteModel(id).shortName;
    expect(name('org/Qwen4-35B-A3B-NVFP4-FP8-Attn'), 'Qwen4 35B');
    expect(name('Llama-3.1-8B-Instruct'), 'Llama 3.1 8B');
    expect(name('Mixtral-8x7B-v0.1'), 'Mixtral 8x7B');
    expect(name('nemochonk-nano'), 'nemochonk-nano');
  });

  test('tells a refused setting from a failing server', () async {
    var status = 400;
    handler = (request) async {
      request.response.statusCode = status;
      await request.response.close();
    };
    expect(await client.renderPrompt('m', {}), isNull);
    status = 503;
    expect(client.renderPrompt('m', {}), throwsA(isA<ApiException>()));
  });

  test('streams text and reasoning, sending only chosen options', () async {
    late Map<String, Object?> sent;
    handler = (request) async {
      sent =
          jsonDecode(await utf8.decodeStream(request)) as Map<String, Object?>;
      request.response
        ..write(chunk({'role': 'assistant', 'content': ''}))
        ..write(chunk({'reasoning_content': 'hmm'}))
        ..write(chunk({'reasoning': '!'}))
        ..write(chunk({'content': 'Hello'}))
        ..write(chunk({'content': ' there'}, 'stop'))
        ..write(
          'data: {"choices":[],"usage":{"prompt_tokens":7,"completion_tokens":3}}\n\n',
        )
        ..write('data: [DONE]\n\n');
      await request.response.close();
    };
    final deltas = await chat(options: const ChatOptions(temperature: 0.5))
        .toList();
    expect(deltas.map((d) => d.text).join(), 'Hello there');
    expect(deltas.map((d) => d.reasoning).join(), 'hmm!');
    expect((deltas.last.promptTokens, deltas.last.completionTokens), (7, 3));
    expect(sent['temperature'], 0.5);
    expect(sent.containsKey('top_p'), isFalse);
    expect(sent.containsKey('max_tokens'), isFalse);
  });

  test('reassembles characters split across network chunks', () async {
    handler = (request) async {
      request.response.bufferOutput = false;
      final raw =
          'data: {"choices":[{"delta":{"content":"नमस्ते 👋"},"finish_reason":"stop"}]}\n\n';
      for (final byte in utf8.encode(raw)) {
        request.response.add([byte]);
        await request.response.flush();
      }
      await request.response.close();
    };
    expect((await chat().toList()).single.text, 'नमस्ते 👋');
  });

  test('shows the server error message', () async {
    handler = (request) async {
      request.response
        ..statusCode = 400
        ..write('{"error":{"message":"context too long"}}');
      await request.response.close();
    };
    await expectLater(
      chat().toList(),
      throwsA(
        isA<ApiException>()
            .having((e) => e.message, 'message', 'context too long')
            .having((e) => e.statusCode, 'status', 400),
      ),
    );
  });

  test('reports a reply that was cut off', () async {
    handler = (request) async {
      request.response.write(chunk({'content': 'half'}));
      await request.response.close();
    };
    await expectLater(chat().toList(), throwsA(isA<ApiException>()));
  });

  test('cancel keeps received text and ends cleanly', () async {
    final hold = Completer<void>();
    addTearDown(hold.complete);
    handler = (request) async {
      request.response.bufferOutput = false;
      request.response.write(chunk({'content': 'partial'}));
      await request.response.flush();
      await hold.future;
    };
    final cancel = CancelToken();
    final received = <String>[];
    await for (final delta in chat(cancel: cancel)) {
      received.add(delta.text);
      cancel.cancel();
    }
    expect(received, ['partial']);
  }, timeout: const Timeout(Duration(seconds: 10)));

  test('cancel works before the first token', () async {
    final hold = Completer<void>();
    addTearDown(hold.complete);
    handler = (request) => hold.future;
    final cancel = CancelToken();
    Timer(const Duration(milliseconds: 200), cancel.cancel);
    expect(await chat(cancel: cancel).toList(), isEmpty);
  }, timeout: const Timeout(Duration(seconds: 10)));

  test('joins streamed tool call fragments', () async {
    Map<String, Object?> part(Map<String, Object?> function, [String? id]) => {
      'tool_calls': [
        {'index': 0, 'id': ?id, 'function': function},
      ],
    };
    handler = (request) async {
      request.response
        ..write(chunk(part({'name': 'calculator', 'arguments': ''}, 'c1')))
        ..write(chunk(part({'arguments': '{"expression":'})))
        ..write(chunk(part({'arguments': '"1+1"}'}), 'tool_calls'));
      await request.response.close();
    };
    final call = (await chat().toList())
        .expand((d) => d.toolCalls)
        .reduce((a, b) => a.join(b));
    expect((call.id, call.name), ('c1', 'calculator'));
    expect(call.arguments, '{"expression":"1+1"}');
  });

  test('sends images as content parts', () {
    final json = const ApiMessage(
      'user',
      'what is this',
      images: ['data:image/png;base64,AA=='],
    ).toJson();
    expect((json['content'] as List).map((p) => (p as Map)['type']), [
      'text',
      'image_url',
    ]);
  });
}
