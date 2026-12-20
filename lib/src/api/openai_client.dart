import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// A server the user has configured. Works with anything that speaks the
/// OpenAI Chat Completions API: vLLM, Ollama, llama.cpp, LM Studio, SGLang.
class ServerConfig {
  const ServerConfig({required this.baseUrl, this.apiKey});

  final Uri baseUrl;
  final String? apiKey;

  /// Turns what people actually type ("100.64.0.1:8000") into an API base URL.
  ///
  /// A missing scheme becomes http, since most self-hosted servers have no
  /// certificate, and a missing path becomes /v1.
  static Uri parseBaseUrl(String input) {
    var text = input.trim();
    if (text.isEmpty) throw const FormatException('Enter a server address.');
    if (!text.contains('://')) text = 'http://$text';

    final uri = Uri.tryParse(text);
    if (uri == null ||
        uri.host.isEmpty ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw const FormatException('That is not a valid server address.');
    }
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    return Uri(
      scheme: uri.scheme,
      userInfo: uri.userInfo,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      pathSegments: segments.isEmpty ? const ['v1'] : segments,
    );
  }

  Uri endpoint(String path) => baseUrl.replace(
    pathSegments: [...baseUrl.pathSegments, ...path.split('/')],
  );
}

/// Explains a failed connection in words that help the user to fix it.
String connectionProblem(String message, {String server = 'server'}) {
  final text = message.toLowerCase();
  if (text.contains('host lookup')) {
    return "Can't find the $server. Check its address. If you reach it through "
        "a VPN such as Tailscale, check that it's connected on this device.";
  }
  if (text.contains('connection refused')) {
    return 'The $server refused the connection. Check that it is running and '
        'that the port is right.';
  }
  return 'Could not reach the $server: $message';
}

/// One message in the request. [images] are data URLs.
class ApiMessage {
  const ApiMessage(
    this.role,
    this.text, {
    this.images = const [],
    this.toolCalls = const [],
    this.toolCallId,
  });

  final String role;
  final String text;
  final List<String> images;

  /// Calls the assistant made, and on a `tool` message, which one it answers.
  final List<ToolCall> toolCalls;
  final String? toolCallId;

  Map<String, Object?> toJson() => {
    'role': role,
    'tool_call_id': ?toolCallId,
    if (toolCalls.isNotEmpty)
      'tool_calls': [for (final call in toolCalls) call.toJson()],
    'content': images.isEmpty
        ? text
        : [
            if (text.isNotEmpty) {'type': 'text', 'text': text},
            for (final url in images)
              {
                'type': 'image_url',
                'image_url': {'url': url},
              },
          ],
  };
}

/// A request from the model to run a tool. While streaming, this is a fragment
/// to be joined with others of the same [index].
class ToolCall {
  const ToolCall({
    this.index = 0,
    this.id = '',
    this.name = '',
    this.arguments = '',
  });

  final int index;
  final String id;
  final String name;

  /// JSON text, as the model wrote it.
  final String arguments;

  ToolCall join(ToolCall next) => ToolCall(
    index: index,
    id: id.isEmpty ? next.id : id,
    name: name.isEmpty ? next.name : name,
    arguments: arguments + next.arguments,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'type': 'function',
    'function': {
      'name': name,
      'arguments': arguments.trim().isEmpty ? '{}' : arguments,
    },
  };
}

/// Sampling settings. Null means "use the server's default".
class ChatOptions {
  const ChatOptions({
    this.temperature,
    this.topP,
    this.maxTokens,
    this.extra = const {},
  });

  final double? temperature;
  final double? topP;
  final int? maxTokens;

  /// Model-specific fields, such as how to turn thinking on or off.
  final Map<String, Object?> extra;

  Map<String, Object?> toJson() => {
    'temperature': ?temperature,
    'top_p': ?topP,
    'max_tokens': ?maxTokens,
    ...extra,
  };
}

class RemoteModel {
  const RemoteModel(this.id, {this.root, this.contextLength});

  final String id;

  /// What vLLM actually loaded, when [id] is only a served alias.
  final String? root;

  /// The real model name when [root] is a repository such as `Qwen/Qwen3-8B`,
  /// otherwise [id]. A local path says nothing useful.
  String get displayName {
    final path = root ?? '';
    final isRepo = RegExp(r'^[\w.-]+/[\w.-]+$').hasMatch(path);
    return (isRepo ? path : id).split('/').last;
  }

  /// [displayName] up to its size, without build details:
  /// `Qwen4-35B-A3B-FP8` becomes `Qwen4 35B`.
  String get shortName {
    final size = RegExp(
      r'^.+?[-_](\d+x)?\d+(\.\d+)?[bm](?=[-_.]|$)',
      caseSensitive: false,
    ).stringMatch(displayName);
    return size?.replaceAll(RegExp('[-_]'), ' ') ?? displayName;
  }

  /// vLLM reports this as `max_model_len`; most other servers omit it.
  final int? contextLength;
}

/// A piece of a streaming reply.
class ChatDelta {
  const ChatDelta({
    this.text = '',
    this.reasoning = '',
    this.finishReason,
    this.promptTokens,
    this.completionTokens,
    this.toolCalls = const [],
  });

  final String text;
  final String reasoning;
  final String? finishReason;

  /// Token counts, which arrive once at the end.
  final int? promptTokens;
  final int? completionTokens;
  final List<ToolCall> toolCalls;
}

class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Stops a running request, including one still waiting for its first token.
class CancelToken {
  final _completer = Completer<void>();

  bool get isCancelled => _completer.isCompleted;
  Future<void> get whenCancelled => _completer.future;

  void cancel() {
    if (!_completer.isCompleted) _completer.complete();
  }
}

class OpenAiClient {
  OpenAiClient(this.config, {http.Client? httpClient})
    : _http = httpClient ?? http.Client();

  static const _connectTimeout = Duration(seconds: 15);

  final ServerConfig config;
  final http.Client _http;

  Map<String, String> get _headers {
    final key = config.apiKey?.trim() ?? '';
    return {
      'Content-Type': 'application/json',
      if (key.isNotEmpty) 'Authorization': 'Bearer $key',
    };
  }

  Future<List<RemoteModel>> listModels() async {
    final request = http.Request('GET', config.endpoint('models'))
      ..followRedirects = false
      ..headers.addAll(_headers);
    final http.Response response;
    try {
      response = await http.Response.fromStream(await _http.send(request))
          .timeout(_connectTimeout);
    } on TimeoutException {
      throw const ApiException('The server did not answer in time.');
    } on http.ClientException catch (e) {
      throw ApiException(connectionProblem(e.message));
    }
    final body = utf8.decode(response.bodyBytes, allowMalformed: true);
    if (response.statusCode != 200) throw _error(response.statusCode, body);

    final json = _tryDecode(body);
    final data = json is Map ? json['data'] : null;
    if (data is! List) {
      throw const ApiException('The server did not return a model list.');
    }
    return [
      for (final item in data)
        if (item is Map && item['id'] is String)
          RemoteModel(
            item['id'] as String,
            root: item['root'] is String ? item['root'] as String : null,
            contextLength: switch (item['max_model_len']) {
              final num n => n.toInt(),
              _ => null,
            },
          ),
    ];
  }

  /// Asks vLLM to turn a short prompt into tokens without generating anything.
  /// Returns null on servers that lack this endpoint.
  Future<List<Object?>?> renderPrompt(
    String model,
    Map<String, Object?> variables,
  ) async {
    // vLLM serves this beside /v1, not under it.
    final segments = [...config.baseUrl.pathSegments];
    if (segments.lastOrNull == 'v1') segments.removeLast();
    final request =
        http.Request(
            'POST',
            config.baseUrl.replace(pathSegments: [...segments, 'tokenize']),
          )
          ..followRedirects = false
          ..headers.addAll(_headers)
          ..body = jsonEncode({
            'model': model,
            'messages': [const ApiMessage('user', 'hi').toJson()],
            'add_generation_prompt': true,
            'chat_template_kwargs': variables,
          });
    try {
      final response = await http.Response.fromStream(await _http.send(request))
          .timeout(_connectTimeout);
      final status = response.statusCode;
      if (status == 401 || status == 403 || status == 429 || status >= 500) {
        throw ApiException('HTTP $status', statusCode: status);
      }
      if (status != 200) return null;
      final json = _tryDecode(response.body);
      return json is Map && json['tokens'] is List
          ? json['tokens'] as List
          : null;
    } on TimeoutException {
      throw const ApiException('The server took too long to answer.');
    } on http.ClientException catch (e) {
      throw ApiException(e.message);
    }
  }

  /// Streams a reply. Ends normally when [cancel] fires, so the caller keeps
  /// whatever text had already arrived.
  Stream<ChatDelta> streamChat({
    required String model,
    required List<ApiMessage> messages,
    ChatOptions options = const ChatOptions(),
    List<Map<String, Object?>> tools = const [],
    CancelToken? cancel,
  }) async* {
    final request =
        http.AbortableRequest(
            'POST',
            config.endpoint('chat/completions'),
            abortTrigger: cancel?.whenCancelled,
          )
          ..followRedirects = false
          ..headers.addAll(_headers)
          ..body = jsonEncode({
            'model': model,
            'messages': [for (final m in messages) m.toJson()],
            'stream': true,
            'stream_options': {'include_usage': true},
            if (tools.isNotEmpty) 'tools': tools,
            ...options.toJson(),
          });

    try {
      // No timeout here: a long prompt can take minutes to the first token.
      final response = await _http.send(request);
      if (response.statusCode != 200) {
        final body = await response.stream.toBytes();
        throw _error(
          response.statusCode,
          utf8.decode(body, allowMalformed: true),
        );
      }

      var finished = false;
      await for (final data in sseData(response.stream)) {
        if (cancel?.isCancelled ?? false) return;
        if (data == '[DONE]') return;
        final delta = _parseChunk(data);
        if (delta == null) continue;
        if (delta.finishReason != null) finished = true;
        yield delta;
      }
      if (!finished && !(cancel?.isCancelled ?? false)) {
        throw const ApiException(
          'The connection closed before the reply ended.',
        );
      }
    } on http.RequestAbortedException {
      return;
    } on http.ClientException catch (e) {
      if (cancel?.isCancelled ?? false) return;
      throw ApiException(
        e.message.toLowerCase().contains('host lookup') ||
                e.message.toLowerCase().contains('refused')
            ? connectionProblem(e.message)
            : 'Connection lost: ${e.message}',
      );
    }
  }

  void close() => _http.close();

  static ChatDelta? _parseChunk(String data) {
    final json = _tryDecode(data);
    if (json is! Map) return null;
    if (json['error'] != null) throw ApiException(_errorText(json) ?? data);

    final usage = json['usage'];
    int? count(String name) => usage is Map && usage[name] is num
        ? (usage[name] as num).toInt()
        : null;
    final promptTokens = count('prompt_tokens');
    final completionTokens = count('completion_tokens');

    final choices = json['choices'];
    if (choices is! List || choices.isEmpty || choices.first is! Map) {
      return usage is Map
          ? ChatDelta(
              promptTokens: promptTokens,
              completionTokens: completionTokens,
            )
          : null;
    }
    final choice = choices.first as Map;
    final delta = choice['delta'];
    String field(String name) =>
        delta is Map && delta[name] is String ? delta[name] as String : '';

    final calls = delta is Map ? delta['tool_calls'] : null;

    // vLLM has used both names for a reasoning model's thinking.
    final reasoning = field('reasoning_content');
    return ChatDelta(
      text: field('content'),
      reasoning: reasoning.isNotEmpty ? reasoning : field('reasoning'),
      finishReason: choice['finish_reason'] as String?,
      promptTokens: promptTokens,
      completionTokens: completionTokens,
      toolCalls: [
        if (calls is List)
          for (final (i, call) in calls.indexed)
            if (call is Map) _parseToolCall(call, i),
      ],
    );
  }

  static ToolCall _parseToolCall(Map<Object?, Object?> call, int position) {
    final function = call['function'];
    String text(Object? value) => value is String ? value : '';
    return ToolCall(
      index: call['index'] is int ? call['index'] as int : position,
      id: text(call['id']),
      name: function is Map ? text(function['name']) : '',
      arguments: function is Map ? text(function['arguments']) : '',
    );
  }

  static ApiException _error(int status, String body) {
    final detail = _errorText(_tryDecode(body));
    final message = switch (status) {
      401 || 403 => 'The server rejected the API key.',
      >= 300 && < 400 =>
        'The server redirected the request. Check the address.',
      404 => detail ?? 'Not found. Check the address and the model.',
      _ => detail ?? 'The server returned error $status.',
    };
    return ApiException(message, statusCode: status);
  }

  static String? _errorText(Object? json) {
    if (json is! Map) return null;
    final error = json['error'];
    if (error is String) return error;
    if (error is Map && error['message'] is String) {
      return error['message'] as String;
    }
    return json['message'] is String ? json['message'] as String : null;
  }

  static Object? _tryDecode(String text) {
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }
}

/// Yields the payload of each server-sent event. Decoding is incremental, so
/// characters and lines split across network chunks come out whole.
Stream<String> sseData(Stream<List<int>> bytes) async* {
  final lines = bytes
      .transform(const Utf8Decoder(allowMalformed: true))
      .transform(const LineSplitter());
  final data = <String>[];
  await for (final line in lines) {
    if (line.isEmpty) {
      if (data.isNotEmpty) yield data.join('\n');
      data.clear();
    } else if (line.startsWith('data:')) {
      final value = line.substring(5);
      data.add(value.startsWith(' ') ? value.substring(1) : value);
    }
  }
  if (data.isNotEmpty) yield data.join('\n');
}
