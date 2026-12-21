import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'openai_client.dart';

typedef _Json = Map<String, Object?>;

/// A tool that an MCP server offers. Everything here was written by the
/// server, so none of it can be trusted to describe what the tool really does.
class McpTool {
  const McpTool({
    required this.name,
    this.title = '',
    this.description = '',
    this.inputSchema = const {'type': 'object'},
    this.changesThings = false,
  });

  final String name;
  final String title;
  final String description;
  final Map<String, Object?> inputSchema;

  /// Whether the server says that this does more than read, such as sending or
  /// deleting something. Servers that say nothing are taken as before.
  final bool changesThings;

  String get label => title.isEmpty ? name : title;

  Map<String, Object?> toJson() => {
    'name': name,
    'title': title,
    'description': description,
    'inputSchema': inputSchema,
    if (changesThings) 'changes': true,
  };

  /// Null when the server's entry can't be used.
  static McpTool? parse(Object? json) {
    if (json is! Map || json['name'] is! String || json['name'] == '') {
      return null;
    }
    String text(Object? value) => value is String ? value.trim() : '';
    final annotations = json['annotations'];
    final title = text(json['title']);
    final schema = json['inputSchema'];
    final tool = McpTool(
      name: json['name'] as String,
      title: title.isEmpty && annotations is Map
          ? text(annotations['title'])
          : title,
      description: text(json['description']),
      inputSchema: schema is Map ? schema.cast() : const {'type': 'object'},
      // The first is how the app saves it.
      changesThings:
          json['changes'] == true ||
          annotations is Map &&
              annotations['readOnlyHint'] != true &&
              (annotations['readOnlyHint'] == false ||
                  annotations['destructiveHint'] == true),
    );
    final names = tool._headerNames.values;
    final valid = names.every((n) => n is String && _token.hasMatch(n));
    return valid ? tool : null;
  }

  static final _token = RegExp(r"^[!#$%&'*+.^_`|~0-9A-Za-z-]+$");

  /// Arguments the server wants repeated in request headers.
  Map<String, Object?> get _headerNames {
    final properties = inputSchema['properties'];
    return {
      if (properties is Map)
        for (final MapEntry(:key, :value) in properties.entries)
          if (value is Map && value['x-mcp-header'] != null)
            '$key': value['x-mcp-header'],
    };
  }
}

/// Talks to one tool server over MCP's Streamable HTTP transport.
///
/// Current servers (2026-07-28) need no handshake. Older ones do, and may
/// also keep a session.
class McpClient {
  McpClient(
    this.url, {
    this.token,
    this.callTimeout = const Duration(minutes: 2),
    this.approvalTimeout = const Duration(minutes: 10),
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  static const _current = '2026-07-28';
  static const _older = ['2025-11-25', '2025-06-18', '2025-03-26'];
  static const _info = {'name': 'Open Spark', 'version': '1.0.0'};

  /// Longer results would fill up the model's context.
  static const maxResult = 60000;
  static const _shortTimeout = Duration(seconds: 20);

  final Uri url;
  final String? token;
  final Duration callTimeout;
  final Duration approvalTimeout;
  final http.Client _http;

  String? _version;
  String? _session;
  int _lastId = 0;

  /// What the server calls itself, once connected.
  String serverName = '';

  /// The addresses to try for what someone typed. Servers differ in their path
  /// and in whether it ends with a slash.
  static List<Uri> candidates(String input) {
    ServerConfig.parseBaseUrl(input);
    final text = input.trim();
    final uri = Uri.parse(text.contains('://') ? text : 'http://$text')
        .removeFragment();
    final path = uri.path;
    return [
      for (final p
          in path.isEmpty || path == '/'
              ? const ['/mcp', '/mcp/', '/']
              : [
                  path,
                  path.endsWith('/')
                      ? path.substring(0, path.length - 1)
                      : '$path/',
                ])
        uri.replace(path: p),
    ];
  }

  /// Connects to the first of [urls] that is an MCP server. The caller closes
  /// the result.
  static Future<(McpClient, List<McpTool>)> discover(
    List<Uri> urls, {
    String? token,
  }) async {
    ApiException? first;
    for (final url in urls) {
      final client = McpClient(url, token: token);
      try {
        return (client, await client.listTools());
      } on ApiException catch (e) {
        unawaited(client.close());
        first ??= e;
        final status = e.statusCode ?? 0;
        final wrongPath =
            status == 404 || status == 405 || (status >= 300 && status < 400);
        if (!wrongPath) rethrow;
      }
    }
    throw first!;
  }

  Future<List<McpTool>> listTools() async {
    await _connect();
    final tools = <String, McpTool>{};
    final seen = <String>{};
    String? cursor;
    do {
      final result = await _request('tools/list', {'cursor': ?cursor});
      final page = result['tools'];
      if (page is! List) {
        throw const ApiException('The server did not return a tool list.');
      }
      for (final item in page) {
        if (McpTool.parse(item) case final tool?) tools[tool.name] = tool;
      }
      final next = result['nextCursor'];
      cursor = next is String && next.isNotEmpty ? next : null;
    } while (cursor != null && seen.add(cursor) && seen.length < 50);
    return [...tools.values];
  }

  /// Runs a tool once and returns its result as text for the model. Never
  /// repeats a call that the server may have carried out.
  Future<String> callTool(
    McpTool tool,
    Map<String, Object?> arguments, {
    CancelToken? cancel,
  }) async {
    await _connect(cancel);
    Future<_Json> call() => _request(
      'tools/call',
      {'name': tool.name, 'arguments': arguments},
      name: tool.name,
      headers: {
        for (final MapEntry(:key, :value) in tool._headerNames.entries)
          if (arguments[key] case final Object argument)
            'Mcp-Param-$value': _headerValue('$argument'),
      },
      // A gateway may first ask for approval on another device.
      timeout: tool.changesThings ? approvalTimeout : callTimeout,
      cancel: cancel,
    );
    final _Json result;
    try {
      result = await call();
    } on _McpError catch (e) {
      // The server forgot the session, so it can't have run the tool.
      if (e.statusCode != 404 || _session == null) rethrow;
      _version = _session = null;
      await _connect(cancel);
      return _text(await call());
    }
    return _text(result);
  }

  /// Ends the session, if the server keeps one.
  Future<void> close() async {
    try {
      if (_session != null) {
        final request = http.Request('DELETE', url)
          ..followRedirects = false
          ..headers.addAll(_headers);
        await _http.send(request).timeout(const Duration(seconds: 3));
      }
    } on Object {
      // The server cleans up by itself later.
    } finally {
      _http.close();
    }
  }

  static String _text(_Json result) {
    if (result['resultType'] case final type? when type != 'complete') {
      return 'Error: this tool asks for more input, which this app does not '
          'support.';
    }
    final content = result['content'];
    final parts = [
      if (content is List)
        for (final item in content)
          if (item is Map)
            switch (item['type']) {
              'text' => '${item['text'] ?? ''}',
              'resource' => switch (item['resource']) {
                {'text': final String text} => text,
                _ => '[A file that the app cannot read]',
              },
              'resource_link' => '${item['name'] ?? ''} ${item['uri'] ?? ''}',
              final type => '[$type content that the app cannot read]',
            },
    ].where((t) => t.trim().isNotEmpty);
    final structured = result['structuredContent'];
    var text = parts.isEmpty && structured != null
        ? jsonEncode(structured)
        : parts.join('\n\n');
    if (text.isEmpty) text = 'Done. The tool returned nothing.';
    if (text.length > maxResult) {
      text = '${text.substring(0, maxResult)}\n[The rest was cut off.]';
    }
    return result['isError'] == true ? 'Error: $text' : text;
  }

  // Protocol ----------------------------------------------------------------

  /// Finds out which version the server speaks. This asks for its details
  /// rather than trying a tool, which an older server might run twice.
  Future<void> _connect([CancelToken? cancel]) async {
    if (_version != null) return;
    _McpError? refusal;
    _version = _current;
    try {
      final result = await _request('server/discover', {}, cancel: cancel);
      final meta = result['_meta'];
      _readName(
        meta is Map ? meta['io.modelcontextprotocol/serverInfo'] : null,
      );
      final versions = result['supportedVersions'];
      if (versions is! List || versions.contains(_current)) return;
    } on _McpError catch (e) {
      refusal = e;
    } on ApiException {
      _version = null;
      rethrow;
    }

    _version = null;
    final status = refusal?.statusCode ?? 0;
    if (refusal != null &&
        (const [401, 403, 429].contains(status) ||
            (status >= 300 && status < 400))) {
      throw refusal;
    }
    final _Json result;
    try {
      result = await _request('initialize', {
        'protocolVersion': _older.first,
        'capabilities': <String, Object?>{},
        'clientInfo': _info,
      }, cancel: cancel);
    } on _McpError catch (e) {
      if (refusal != null && refusal.isCurrentServer) throw refusal;
      if (e.statusCode == 404 || e.statusCode == 405) {
        throw const ApiException(
          'No MCP server was found at this address. Check the path, which is '
          'often /mcp.',
          statusCode: 404,
        );
      }
      rethrow;
    }
    _readName(result['serverInfo']);
    final version = result['protocolVersion'];
    if (!_older.contains(version)) {
      throw ApiException(
        'This server uses MCP version $version, which the app does not '
        'support.',
      );
    }
    _version = version as String;
    await _send('notifications/initialized', {}, cancel: cancel);
  }

  void _readName(Object? info) {
    if (info is! Map) return;
    final name = [
      info['title'],
      info['name'],
    ].whereType<String>().map((n) => n.trim()).where((n) => n.isNotEmpty);
    serverName = name.firstOrNull ?? '';
    if (serverName.length > 40) serverName = serverName.substring(0, 40);
  }

  Map<String, String> get _headers {
    final key = token?.trim() ?? '';
    return {
      'Content-Type': 'application/json',
      'Accept': 'application/json, text/event-stream',
      if (key.isNotEmpty) 'Authorization': 'Bearer $key',
      'MCP-Protocol-Version': ?_version,
      'Mcp-Session-Id': ?_session,
    };
  }

  /// Headers hold only visible ASCII, so anything else is encoded.
  static String _headerValue(String value) =>
      RegExp(r'^[!-~]([ -~]*[!-~])?$').hasMatch(value) &&
          !value.startsWith('=?base64?')
      ? value
      : '=?base64?${base64Encode(utf8.encode(value))}?=';

  Future<_Json> _request(
    String method,
    _Json params, {
    String? name,
    Map<String, String> headers = const {},
    Duration timeout = _shortTimeout,
    CancelToken? cancel,
  }) async => (await _send(
    method,
    params,
    id: ++_lastId,
    name: name,
    headers: headers,
    timeout: timeout,
    cancel: cancel,
  ))!;

  /// Sends one message. Without an [id] it is a notification, which gets no
  /// answer.
  Future<_Json?> _send(
    String method,
    _Json params, {
    int? id,
    String? name,
    Map<String, String> headers = const {},
    Duration timeout = _shortTimeout,
    CancelToken? cancel,
  }) async {
    final isCurrent = _version == _current;
    final abort = Completer<void>();
    void stop() {
      if (!abort.isCompleted) abort.complete();
    }

    final timer = Timer(timeout, stop);
    unawaited(cancel?.whenCancelled.then((_) => stop()));
    final request =
        http.AbortableRequest('POST', url, abortTrigger: abort.future)
          ..followRedirects = false
          ..headers.addAll(_headers)
          ..headers.addAll({
            if (isCurrent) ...{
              'Mcp-Method': method,
              if (name != null) 'Mcp-Name': _headerValue(name),
              ...headers,
            },
          })
          ..body = jsonEncode({
            'jsonrpc': '2.0',
            'id': ?id,
            'method': method,
            'params': {
              ...params,
              if (isCurrent)
                '_meta': {
                  'io.modelcontextprotocol/protocolVersion': _current,
                  'io.modelcontextprotocol/clientInfo': _info,
                  'io.modelcontextprotocol/clientCapabilities':
                      <String, Object?>{},
                },
            },
          });
    try {
      final response = await _http.send(request);
      final status = response.statusCode;
      if (method == 'initialize') _session = response.headers['mcp-session-id'];
      final isStream = (response.headers['content-type'] ?? '')
          .toLowerCase()
          .startsWith('text/event-stream');
      if (status == 200 && isStream && id != null) {
        // Progress and log messages may come before the answer.
        final found = Completer<_Json?>();
        final events = sseData(response.stream).listen(
          (data) {
            final json = _decode(data);
            if (!found.isCompleted &&
                json != null &&
                json['id'] == id &&
                json['method'] == null) {
              found.complete(json);
            }
          },
          onError: (Object e) {
            if (!found.isCompleted) found.completeError(e);
          },
          onDone: () {
            if (!found.isCompleted) found.complete(null);
          },
        );
        final _Json? answer;
        try {
          answer = await found.future;
        } finally {
          // Some servers leave the stream open after their answer, so don't
          // wait for its end.
          stop();
          unawaited(events.cancel().catchError((_) {}));
        }
        if (answer != null) return _result(answer, status);
        throw const _McpError(
          'The connection closed before the tool server answered.',
          statusCode: 200,
        );
      }
      final body = utf8.decode(
        await response.stream.toBytes(),
        allowMalformed: true,
      );
      if (id == null && status >= 200 && status < 300) return null;
      final json = _decode(body);
      if (status == 200 && json != null) return _result(json, status);
      throw _failure(status, json);
    } on http.RequestAbortedException {
      throw ApiException(
        cancel?.isCancelled ?? false
            ? 'Stopped.'
            : 'The tool server did not answer in time.',
      );
    } on http.ClientException catch (e) {
      throw ApiException(connectionProblem(e.message, server: 'tool server'));
    } finally {
      timer.cancel();
    }
  }

  static _Json _result(_Json json, int status) {
    if (json['result'] case final Map<Object?, Object?> result) {
      return result.cast();
    }
    throw _failure(status, json);
  }

  static _McpError _failure(int status, _Json? json) {
    final error = json?['error'];
    final detail = error is Map && error['message'] is String
        ? error['message'] as String
        : error is String
        ? error
        : null;
    return _McpError(
      switch (status) {
        401 || 403 =>
          'The tool server rejected the key. Servers that need you to sign in '
              'are not supported yet.',
        >= 300 && < 400 =>
          'The tool server redirected the request. Check the address.',
        200 => detail ?? 'The server did not answer as an MCP server.',
        _ => detail ?? 'The tool server returned error $status.',
      },
      statusCode: status,
      code: error is Map && error['code'] is int ? error['code'] as int : null,
    );
  }

  static _Json? _decode(String text) {
    try {
      final json = jsonDecode(text);
      return json is Map ? json.cast() : null;
    } on FormatException {
      return null;
    }
  }
}

/// The server answered, but not with a result.
class _McpError extends ApiException {
  const _McpError(super.message, {super.statusCode, this.code});

  final int? code;

  /// Errors that only servers without a handshake send.
  bool get isCurrentServer => const [-32020, -32021, -32022].contains(code);
}
