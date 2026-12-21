import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:open_spark/src/api/mcp_client.dart';
import 'package:open_spark/src/api/openai_client.dart';
import 'package:open_spark/src/data/models.dart';
import 'package:open_spark/src/tools/tools.dart';
import 'package:test/test.dart';

typedef Handler = FutureOr<void> Function(HttpRequest request, Map json);

void main() {
  late HttpServer server;
  late Handler handler;
  late List<String> log;

  setUp(() async {
    log = [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final body = await utf8.decodeStream(request);
      final json = body.isEmpty ? const {} : jsonDecode(body) as Map;
      log.add('${json['method'] ?? request.method}');
      try {
        await handler(request, json);
        await request.response.close();
      } on IOException {
        // The client hung up.
      }
    });
  });

  tearDown(() => server.close(force: true));

  Uri url([String path = '/mcp']) =>
      Uri.parse('http://127.0.0.1:${server.port}$path');

  void reply(HttpRequest request, Map json, Object result) {
    request.response.headers.contentType = ContentType.json;
    request.response.write(
      jsonEncode({'jsonrpc': '2.0', 'id': json['id'], 'result': result}),
    );
  }

  void fail(HttpRequest request, int status, [int? code, String text = 'no']) {
    request.response.statusCode = status;
    if (code != null) {
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': null,
          'error': {'code': code, 'message': text},
        }),
      );
    }
  }

  const search = {
    'name': 'search',
    'title': 'Web search',
    'description': 'Searches',
    'inputSchema': {
      'type': 'object',
      'properties': {
        'query': {'type': 'string'},
        'region': {'type': 'string', 'x-mcp-header': 'Region'},
      },
    },
  };
  Object text(String value) => {
    'content': [
      {'type': 'text', 'text': value},
    ],
  };

  /// A server of the current version.
  Handler current({Object? Function(HttpRequest, Map)? call}) =>
      (request, json) {
        final headers = request.headers;
        final meta = (json['params'] as Map)['_meta'] as Map;
        expect(headers.value('mcp-protocol-version'), '2026-07-28');
        expect(headers.value('mcp-method'), json['method']);
        expect(meta['io.modelcontextprotocol/protocolVersion'], '2026-07-28');
        switch (json['method']) {
          case 'server/discover':
            reply(request, json, {
              'supportedVersions': ['2026-07-28'],
              '_meta': {
                'io.modelcontextprotocol/serverInfo': {
                  'name': 'demo',
                  'title': 'Demo tools',
                },
              },
            });
          case 'tools/list':
            final cursor = (json['params'] as Map)['cursor'];
            reply(request, json, {
              'tools': [
                cursor == null ? search : {'name': 'second'},
                {'title': 'no name'},
              ],
              if (cursor == null) 'nextCursor': 'more',
            });
          case 'tools/call':
            reply(request, json, call!(request, json)!);
          default:
            fail(request, 404, -32601);
        }
      };

  /// A server that needs a handshake and keeps a session.
  Handler older({
    String version = '2025-06-18',
    int refusal = 400,
    Set<String>? sessions,
    Object? Function(HttpRequest, Map)? call,
  }) {
    final open = sessions ?? {};
    return (request, json) {
      final session = request.headers.value('mcp-session-id');
      if (json['method'] == 'initialize') {
        final id = 's${open.length + 1}';
        open.add(id);
        request.response.headers.set('Mcp-Session-Id', id);
        reply(request, json, {
          'protocolVersion': version,
          'serverInfo': {'name': 'old'},
        });
        return;
      }
      if (session == null) return fail(request, refusal, -32000);
      if (!open.contains(session)) return fail(request, 404);
      expect(request.headers.value('mcp-protocol-version'), version);
      expect(request.headers.value('mcp-method'), isNull);
      switch (json['method']) {
        case 'notifications/initialized':
          expect(json.containsKey('id'), isFalse);
          request.response.statusCode = 202;
        case 'tools/list':
          reply(request, json, {
            'tools': [search],
          });
        case 'tools/call':
          reply(request, json, call!(request, json)!);
      }
    };
  }

  test('finds the path, name and tools from just an address', () async {
    handler = current();
    final (client, tools) = await McpClient.discover(
      McpClient.candidates('127.0.0.1:${server.port}'),
    );
    expect(client.url.path, '/mcp');
    expect(client.serverName, 'Demo tools');
    expect(tools.map((t) => t.label), ['Web search', 'second']);
    await client.close();
    expect(log, ['server/discover', 'tools/list', 'tools/list']);
  });

  test('tries other paths, and follows no redirect', () async {
    final inner = current();
    handler = (request, json) async {
      if (request.uri.path == '/') return await inner(request, json);
      if (request.uri.path == '/mcp/') return fail(request, 404);
      request.response.statusCode = 307;
      request.response.headers.set('location', 'http://example.com/');
    };
    final (client, _) = await McpClient.discover(
      McpClient.candidates('http://127.0.0.1:${server.port}/'),
    );
    expect(client.url.path, '/');
  });

  test('keeps the path and query someone typed', () {
    expect(McpClient.candidates('host/a/mcp/?x=1').map((u) => '$u'), [
      'http://host/a/mcp/?x=1',
      'http://host/a/mcp?x=1',
    ]);
    expect(() => McpClient.candidates(' '), throwsFormatException);
  });

  test('sends the key, tool name and header arguments', () async {
    late HttpHeaders headers;
    handler = current(
      call: (request, json) {
        headers = request.headers;
        final params = json['params'] as Map;
        return text('${params['name']} ${params['arguments']}');
      },
    );
    final client = McpClient(url(), token: ' secret ');
    final tool = McpTool.parse(search)!;
    expect(
      await client.callTool(tool, {'query': 'cats', 'region': 'Köln'}),
      'search {query: cats, region: Köln}',
    );
    expect(headers.value('authorization'), 'Bearer secret');
    expect(headers.value('mcp-name'), 'search');
    expect(
      headers.value('mcp-param-region'),
      '=?base64?${base64Encode(utf8.encode('Köln'))}?=',
    );
  });

  for (final refusal in [400, 404, 200]) {
    test('falls back to older servers that answer $refusal', () async {
      handler = older(refusal: refusal, call: (_, _) => text('ok'));
      final client = McpClient(url());
      final tools = await client.listTools();
      expect(client.serverName, 'old');
      expect(await client.callTool(tools.single, {}), 'ok');
      await client.close();
      expect(log, [
        'server/discover',
        'initialize',
        'notifications/initialized',
        'tools/list',
        'tools/call',
        'DELETE',
      ]);
    });
  }

  test('starts again when the session is forgotten', () async {
    final sessions = <String>{};
    var calls = 0;
    handler = older(
      sessions: sessions,
      call: (_, _) {
        calls++;
        return text('ok');
      },
    );
    final client = McpClient(url());
    final tools = await client.listTools();
    sessions
      ..clear()
      ..add('other');
    expect(await client.callTool(tools.single, {}), 'ok');
    expect(calls, 1);
  });

  test('refuses versions it does not know', () async {
    handler = older(version: '1999-01-01');
    await expectLater(
      McpClient(url()).listTools(),
      throwsA(
        isA<ApiException>().having((e) => e.message, 'text', contains('1999')),
      ),
    );
  });

  test('reads a streamed answer after progress messages', () async {
    final inner = current();
    handler = (request, json) async {
      if (json['method'] != 'tools/call') return inner(request, json);
      request.response.bufferOutput = false;
      request.response.headers.set('content-type', 'text/event-stream');
      request.response.write(
        ': hello\n\n'
        'data: {"jsonrpc":"2.0","method":"notifications/progress"}\n\n'
        'event: message\n'
        'data: ${jsonEncode({'jsonrpc': '2.0', 'id': json['id'], 'result': text('late')})}\n\n',
      );
      await request.response.flush();
      // Stays open, as some servers do.
      await Future<void>.delayed(const Duration(seconds: 2));
    };
    final clock = Stopwatch()..start();
    expect(
      await McpClient(url()).callTool(const McpTool(name: 'x'), {}),
      'late',
    );
    expect(clock.elapsed, lessThan(const Duration(seconds: 2)));
  });

  test('turns every kind of result into text', () async {
    Object? result;
    handler = current(call: (_, _) => result);
    final client = McpClient(url());
    Future<String> run(Object value) {
      result = value;
      return client.callTool(const McpTool(name: 'x'), {});
    }

    expect(await run({'content': [], 'isError': true}), startsWith('Error: '));
    expect(
      await run({
        'content': [],
        'structuredContent': {'a': 1},
      }),
      '{"a":1}',
    );
    expect(
      await run({
        'content': [
          {'type': 'image', 'data': 'AAAA', 'mimeType': 'image/png'},
          {
            'type': 'resource',
            'resource': {'uri': 'a', 'text': 'inside'},
          },
        ],
      }),
      allOf(contains('image content'), contains('inside')),
    );
    expect(
      await run({'resultType': 'input_required', 'inputRequests': {}}),
      startsWith('Error'),
    );
    final long = await run(text('x' * 100000));
    expect(long.length, lessThan(McpClient.maxResult + 50));
  });

  test('explains a rejected key and does not try another version', () async {
    handler = (request, _) => fail(request, 401);
    await expectLater(
      McpClient.discover([url(), url('/')]),
      throwsA(
        isA<ApiException>().having((e) => e.message, 'text', contains('key')),
      ),
    );
    expect(log, ['server/discover']);
  });

  test('explains an address without an MCP server', () async {
    handler = (request, _) => fail(request, 404);
    await expectLater(
      McpClient.discover(McpClient.candidates('127.0.0.1:${server.port}')),
      throwsA(
        isA<ApiException>().having(
          (e) => e.message,
          'text',
          contains('No MCP server'),
        ),
      ),
    );
  });

  test('gives up on a slow tool, and stops when asked', () async {
    final inner = current();
    handler = (request, json) async {
      if (json['method'] != 'tools/call') return inner(request, json);
      await Future<void>.delayed(const Duration(seconds: 5));
    };
    const tool = McpTool(name: 'x');
    final client = McpClient(
      url(),
      callTimeout: const Duration(milliseconds: 300),
    );
    await expectLater(
      client.callTool(tool, {}),
      throwsA(
        isA<ApiException>().having((e) => e.message, 'text', contains('time')),
      ),
    );
    final cancel = CancelToken();
    Timer(const Duration(milliseconds: 200), cancel.cancel);
    await expectLater(
      McpClient(url()).callTool(tool, {}, cancel: cancel),
      throwsA(isA<ApiException>().having((e) => e.message, 'text', 'Stopped.')),
    );
    expect(log.where((m) => m == 'tools/call').length, 2);
  });

  group('access', () {
    const a = McpTool(name: 'a', description: 'one');
    const empty = ToolServer(id: '1', name: 'S', url: 'http://s/mcp');

    test('new tools are off', () {
      final server = empty.withTools([a]);
      expect(server.accessOf(a), ToolAccess.off);
      expect(toolsTurnedOn([server]), isEmpty);
    });

    test('a changed tool asks again and a removed one is forgotten', () {
      final on = empty.withTools([a]).withAccess({'a': ToolAccess.always});
      expect(on.withTools([a]).accessOf(a), ToolAccess.always);
      const changed = McpTool(name: 'a', description: 'two');
      expect(on.withTools([changed]).accessOf(changed), ToolAccess.ask);
      expect(on.withTools([]).withTools([a]).accessOf(a), ToolAccess.off);
    });

    test('tools that change something always ask', () {
      McpTool tool(Object? annotations) =>
          McpTool.parse({'name': 'a', 'annotations': annotations})!;
      expect(tool(null).changesThings, isFalse);
      expect(tool({'readOnlyHint': true}).changesThings, isFalse);
      // By default, a hint about destruction only counts for writing tools.
      expect(
        tool({'readOnlyHint': true, 'destructiveHint': true}).changesThings,
        isFalse,
      );
      expect(tool({'destructiveHint': true}).changesThings, isTrue);
      final send = tool({'readOnlyHint': false, 'destructiveHint': false});
      final server = empty.withTools([send]).withAccess({
        'a': ToolAccess.always,
      });
      expect(server.accessOf(send), ToolAccess.ask);
      final loaded = ToolServer.fromJson(
        (jsonDecode(jsonEncode(server)) as Map).cast(),
      );
      expect(loaded.tools.single.changesThings, isTrue);
      expect(loaded.accessOf(loaded.tools.single), ToolAccess.ask);
      // Harmless before and dangerous now: a new decision.
      final before = empty.withTools([tool(null)]).withAccess({
        'a': ToolAccess.always,
      });
      expect(before.withTools([send]).access['a'], ToolAccess.ask);
    });

    test('survives being saved', () {
      final server = empty.withTools([McpTool.parse(search)!]).withAccess({
        'search': ToolAccess.always,
      });
      final loaded = ToolServer.fromJson(
        (jsonDecode(jsonEncode(server)) as Map).cast(),
      );
      expect(jsonEncode(loaded), jsonEncode(server));
      expect(loaded.withTools([McpTool.parse(search)!]).toolsOn, 1);
      expect(
        loaded
            .withTools([McpTool.parse(search)!])
            .accessOf(loaded.tools.single),
        ToolAccess.always,
      );
    });

    test('gives the model names that are valid and different', () {
      const odd = McpTool(name: 'web.find it');
      const taken = McpTool(name: 'calculator');
      ToolServer server(String id) =>
          ToolServer(
            id: id,
            name: id,
            url: 'http://$id/mcp',
          ).withTools([odd, taken]).withAccess({
            'web.find it': ToolAccess.ask,
            'calculator': ToolAccess.ask,
          });
      final tools = toolsTurnedOn([server('x'), server('y')]);
      expect(tools.keys, [
        'web_find_it',
        'calculator_2',
        'web_find_it_2',
        'calculator_3',
      ]);
      expect(tools['web_find_it_2']!.$1.id, 'y');
    });
  });
}
