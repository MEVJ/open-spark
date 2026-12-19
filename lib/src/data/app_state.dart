import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

import '../api/model_card.dart';
import '../api/openai_client.dart';
import '../api/thinking.dart';
import '../net/allowed_hosts.dart';
import '../tools/tools.dart';
import 'database.dart';
import 'models.dart';

/// Everything the screens show. One reply is generated at a time.
class AppState extends ChangeNotifier {
  AppState._(this._db);

  static Future<AppState> load(AppDatabase db) async {
    final state = AppState._(db);
    await state._read();
    return state;
  }

  final AppDatabase _db;
  final _secure = const FlutterSecureStorage(
    // The other keychain needs a paid Apple developer account.
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
  );

  List<ProviderConfig> providers = [];
  List<Preset> presets = [];
  List<Chat> chats = [];
  Chat? current;
  Selection _selection = const Selection();
  String? _presetId;

  final Map<String, String> _keys = {};
  final Map<String, List<RemoteModel>> models = {};
  final Map<String, String> modelErrors = {};
  final Map<String, ModelCard> _cards = {};

  /// Models whose server turned out not to accept tools.
  final Set<String> _withoutTools = {};

  /// Stops a confused model from calling tools forever.
  static const _maxToolRounds = 8;

  bool toolsEnabled = true;
  ThemeMode themeMode = ThemeMode.system;

  Chat? _running;
  CancelToken? _cancel;
  Timer? _paint;

  Selection get selection => _selection;
  Preset? get preset => presets.where((p) => p.id == _presetId).firstOrNull;
  bool get isBusy => _running != null;
  bool isGenerating(Chat? chat) => chat != null && identical(chat, _running);

  ModelCard get card => cardFor(_selection.providerId, _selection.model);
  ModelCard cardFor(String? providerId, String? model) =>
      _cards['$providerId|$model'] ?? const ModelCard();

  /// True until the chosen model's settings are known for the first time.
  bool get isDetecting =>
      _selection.model != null &&
      !modelErrors.containsKey(_selection.providerId) &&
      !_cards.containsKey('${_selection.providerId}|${_selection.model}');

  String modelName(String? providerId, String model) =>
      models[providerId]?.where((m) => m.id == model).firstOrNull?.shortName ??
      model.split('/').last;

  // Storage -----------------------------------------------------------------

  Future<void> _read() async {
    Future<List<T>> list<T>(String key, T Function(Json) parse) async => [
      for (final item in jsonDecode(await _db.setting(key) ?? '[]') as List)
        parse((item as Map).cast()),
    ];
    providers = await list('providers', ProviderConfig.fromJson);
    presets = await list('presets', Preset.fromJson);
    _selection = Selection.fromJson(
      (jsonDecode(await _db.setting('selection') ?? '{}') as Map).cast(),
    );
    toolsEnabled = await _db.setting('tools') != 'off';
    themeMode =
        ThemeMode.values.asNameMap()[await _db.setting('theme')] ??
        ThemeMode.system;
    // Last time's results, so the options are there before the server answers.
    final cards = jsonDecode(await _db.setting('cards') ?? '{}') as Map;
    for (final MapEntry(:key, :value) in cards.entries) {
      _cards[key as String] = ModelCard.fromJson((value as Map).cast());
    }
    await _db.deleteExpired();
    chats = await _db.chats();
    for (final p in providers) {
      try {
        final key = await _secure.read(key: 'key_${p.id}');
        if (key != null) _keys[p.id] = key;
      } on PlatformException {
        // Without its key the server shows an error, and it can be re-entered.
      }
    }
    _allowHosts();
    unawaited(refreshModels());
  }

  void _allowHosts() => AllowedHosts.replaceAll([
    for (final p in providers) ServerConfig.parseBaseUrl(p.url),
  ]);

  Future<void> _saveProviders() => _db.putSetting(
    'providers',
    jsonEncode([for (final p in providers) p.toJson()]),
  );
  Future<void> _savePresets() => _db.putSetting(
    'presets',
    jsonEncode([for (final p in presets) p.toJson()]),
  );

  /// Also run when the app returns to the foreground, since Android can keep
  /// it alive for weeks.
  Future<void> cleanUp() async {
    if (isBusy) return;
    await _db.deleteExpired();
    final cutoff = DateTime.now().subtract(AppDatabase.retention);
    chats.removeWhere((c) => c.updatedAt.isBefore(cutoff));
    if (current case final chat? when !chats.contains(chat)) current = null;
    notifyListeners();
  }

  Future<Set<String>> search(String query) => _db.searchChats(query);
  Future<List<ModelUsage>> usage() => _db.usage();
  Future<void> clearMetrics() => _db.clearMetrics();

  void _sortChats() => chats.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  // Providers ---------------------------------------------------------------

  String apiKeyOf(String providerId) => _keys[providerId] ?? '';

  OpenAiClient _client(ProviderConfig p) => OpenAiClient(
    ServerConfig(
      baseUrl: ServerConfig.parseBaseUrl(p.url),
      apiKey: _keys[p.id],
    ),
  );

  /// Connects before saving, so a bad address never becomes a provider.
  Future<void> saveProvider({
    String? id,
    required String name,
    required String url,
    required String apiKey,
  }) async {
    final uri = ServerConfig.parseBaseUrl(url);
    final client = OpenAiClient(ServerConfig(baseUrl: uri, apiKey: apiKey));
    final List<RemoteModel> found;
    try {
      found = await AllowedHosts.whileTesting(uri, client.listModels);
    } finally {
      client.close();
    }

    final provider = ProviderConfig(
      id: id ?? newId(),
      name: name.trim().isEmpty ? uri.authority : name.trim(),
      url: uri.toString(),
    );
    final key = apiKey.trim();
    try {
      if (key.isNotEmpty) {
        await _secure.write(key: 'key_${provider.id}', value: key);
      } else if (_keys.containsKey(provider.id)) {
        await _secure.delete(key: 'key_${provider.id}');
      }
    } on PlatformException {
      // Happens on Linux desktops without a keyring.
      throw const ApiException(
        "The API key couldn't be saved. Check that your system's password "
        'storage is on and unlocked.',
      );
    }
    key.isEmpty ? _keys.remove(provider.id) : _keys[provider.id] = key;
    final index = providers.indexWhere((p) => p.id == provider.id);
    index < 0 ? providers.add(provider) : providers[index] = provider;
    await _saveProviders();
    _allowHosts();
    _setModels(provider, found);
    notifyListeners();
  }

  Future<void> deleteProvider(ProviderConfig provider) async {
    if (_running?.selection.providerId == provider.id) stop();
    providers.remove(provider);
    models.remove(provider.id);
    modelErrors.remove(provider.id);
    _cards.removeWhere((key, _) => key.startsWith('${provider.id}|'));
    await _saveCards();
    if (_keys.remove(provider.id) != null) {
      try {
        await _secure.delete(key: 'key_${provider.id}');
      } on PlatformException {
        // The server still has to go, even if the password storage is locked.
      }
    }
    await _saveProviders();
    _allowHosts();
    if (_selection.providerId == provider.id) _selection = const Selection();
    _pickDefault();
    notifyListeners();
  }

  Future<void> _saveCards() => _db.putSetting('cards', jsonEncode(_cards));

  /// Asks every server again what it runs and which settings work. A server
  /// can be restarted with another model at any time.
  Future<void> refreshModels() => Future.wait([
    for (final p in [...providers]) _refresh(p),
  ]);

  Future<void> _refresh(ProviderConfig provider) async {
    final client = _client(provider);
    try {
      final found = await client.listModels();
      // It may have been edited or deleted meanwhile.
      if (providers.contains(provider)) _setModels(provider, found);
    } on ApiException catch (e) {
      if (providers.contains(provider)) modelErrors[provider.id] = e.message;
    } finally {
      client.close();
    }
    notifyListeners();
  }

  void _setModels(ProviderConfig provider, List<RemoteModel> found) {
    modelErrors.remove(provider.id);
    models[provider.id] = found;
    _pickDefault();
    unawaited(_detect(provider, found));
  }

  Future<void> _detect(ProviderConfig provider, List<RemoteModel> found) async {
    final client = _client(provider);
    try {
      for (final model in found) {
        final key = '${provider.id}|${model.id}';
        final guess = ModelCard.fromName('${model.id} ${model.root ?? ''}');
        ModelCard card;
        try {
          card =
              await ModelCard.probe((v) => client.renderPrompt(model.id, v)) ??
              guess;
        } on ApiException {
          // A connection problem says nothing about the model.
          card = _cards[key] ?? guess;
        }
        if (!providers.contains(provider)) return;
        _cards[key] = card;
        notifyListeners();
      }
      await _saveCards();
    } finally {
      client.close();
    }
  }

  void _pickDefault() {
    if (_selection.model != null) return;
    for (final p in providers) {
      final first = models[p.id]?.firstOrNull;
      if (first != null) {
        _selection = Selection(providerId: p.id, model: first.id);
        return;
      }
    }
  }

  // Choosing a model, effort or preset --------------------------------------

  void setThemeMode(ThemeMode value) {
    themeMode = value;
    _db.putSetting('theme', value.name);
    notifyListeners();
  }

  void setToolsEnabled(bool value) {
    toolsEnabled = value;
    _withoutTools.clear();
    _db.putSetting('tools', value ? 'on' : 'off');
    notifyListeners();
  }

  /// Whether the server refused tools for the chosen model.
  bool get toolsUnsupported =>
      _withoutTools.contains('${_selection.providerId}|${_selection.model}');

  void select(Selection value) {
    _selection = value;
    _db.putSetting('selection', jsonEncode(value.toJson()));
    _rememberInChat();
  }

  void usePreset(Preset? value) {
    _presetId = value?.id;
    if (value?.selection case final choice?) _selection = choice;
    _rememberInChat();
  }

  void _rememberInChat() {
    final chat = current;
    if (chat != null) {
      chat
        ..selection = _selection
        ..presetId = _presetId;
      _db.putChat(chat);
    }
    notifyListeners();
  }

  Future<void> savePreset(Preset value) async {
    final index = presets.indexWhere((p) => p.id == value.id);
    index < 0 ? presets.add(value) : presets[index] = value;
    await _savePresets();
    notifyListeners();
  }

  Future<void> deletePreset(Preset value) async {
    presets.removeWhere((p) => p.id == value.id);
    await _savePresets();
    notifyListeners();
  }

  // Chats -------------------------------------------------------------------

  void newChat() {
    current = null;
    notifyListeners();
  }

  Future<void> openChat(Chat chat) async {
    chat.messages ??= await _db.messages(chat.id);
    current = chat;
    if (chat.selection.model != null) _selection = chat.selection;
    _presetId = chat.presetId;
    notifyListeners();
  }

  Future<void> renameChat(Chat chat, String title) async {
    if (title.trim().isEmpty) return;
    chat.title = title.trim();
    await _db.putChat(chat);
    notifyListeners();
  }

  Future<void> deleteChat(Chat chat) async {
    if (isGenerating(chat)) stop();
    chats.remove(chat);
    if (identical(current, chat)) current = null;
    notifyListeners();
    await _db.deleteChat(chat.id);
  }

  Future<void> send(
    String text, {
    List<Attachment> attachments = const [],
  }) async {
    if (isBusy || (text.trim().isEmpty && attachments.isEmpty)) return;
    var chat = current;
    if (chat == null) {
      // "Summarize this" would say little in the history.
      final line = attachments.isNotEmpty
          ? attachments.first.name
          : text.trim().split('\n').first;
      chat = Chat(
        id: newId(),
        title: line.length > 60 ? '${line.substring(0, 60)}…' : line,
        updatedAt: DateTime.now(),
        messages: [],
      );
      chats.add(chat);
      current = chat;
    }
    final messages = chat.messages!;
    final message = Message(
      isUser: true,
      text: text.trim(),
      attachments: attachments,
    );
    messages.add(message);
    chat
      ..selection = _selection
      ..presetId = _presetId
      ..updatedAt = DateTime.now();
    _sortChats();
    await _db.putChat(chat);
    await _db.putMessage(chat.id, messages.length - 1, message);
    await _generate(chat, messages);
  }

  /// Rewrites an earlier question and answers it again, dropping what followed.
  Future<void> editAndResend(Message message, String text) async {
    final chat = current;
    final messages = chat?.messages;
    if (isBusy ||
        chat == null ||
        messages == null ||
        (text.trim().isEmpty && message.attachments.isEmpty)) {
      return;
    }
    final index = messages.indexOf(message);
    if (index < 0) return;
    messages.removeRange(index, messages.length);
    await _db.deleteMessagesFrom(chat.id, index);
    await send(text, attachments: message.attachments);
  }

  /// Replaces the last reply, or answers a message that never got one.
  Future<void> regenerate() async {
    final chat = current;
    final messages = chat?.messages;
    if (isBusy || chat == null || messages == null || messages.isEmpty) return;
    if (!messages.last.isUser) messages.removeLast();
    await _db.deleteMessagesFrom(chat.id, messages.length);
    await _generate(chat, messages);
  }

  void stop() => _cancel?.cancel();

  Future<void> _generate(Chat chat, List<Message> messages) async {
    final provider = providers
        .where((p) => p.id == chat.selection.providerId)
        .firstOrNull;
    final model = chat.selection.model;
    final preset = presets.where((p) => p.id == chat.presetId).firstOrNull;
    final instructions = preset?.instructions.trim() ?? '';
    final history = [
      if (instructions.isNotEmpty) ApiMessage('system', instructions),
      for (final m in messages)
        if (m.isUser)
          ApiMessage(
            'user',
            [
              for (final a in m.attachments) a.prompt,
              m.text,
            ].where((t) => t.isNotEmpty).join('\n\n'),
            images: [
              for (final a in m.attachments)
                for (final image in a.images)
                  'data:image/jpeg;base64,${base64Encode(image)}',
            ],
          )
        // Old thinking is left out: it wastes context, and models expect it.
        else if (splitThinking(m.text).answer case final answer
            when answer.isNotEmpty)
          ApiMessage('assistant', answer),
    ];

    final reply = Message(isUser: false);
    final position = messages.length;
    messages.add(reply);
    if (provider == null || model == null) {
      reply.error = 'Choose a model first.';
      notifyListeners();
      return;
    }

    _running = chat;
    final cancel = _cancel = CancelToken();
    notifyListeners();

    final client = _client(provider);
    final clock = Stopwatch()..start();
    var lastSaved = 0;
    int? firstTokenMs, promptTokens, completionTokens;
    try {
      final toolKey = '${provider.id}|$model';
      for (var round = 0; ; round++) {
        final offerTools =
            toolsEnabled &&
            round < _maxToolRounds &&
            !_withoutTools.contains(toolKey);
        final calls = <int, ToolCall>{};
        final textBefore = reply.text.length;
        try {
          final stream = client.streamChat(
            model: model,
            messages: history,
            tools: [
              if (offerTools)
                for (final tool in builtInTools) tool.toJson(),
            ],
            options: ChatOptions(
              temperature: preset?.temperature,
              extra: cardFor(
                provider.id,
                model,
              ).requestFields(chat.selection.effort),
            ),
            cancel: cancel,
          );
          await for (final delta in stream) {
            final now = clock.elapsedMilliseconds;
            if (delta.text.isNotEmpty || delta.reasoning.isNotEmpty) {
              firstTokenMs ??= now;
            }
            for (final part in delta.toolCalls) {
              calls[part.index] = calls[part.index]?.join(part) ?? part;
            }
            if (delta.promptTokens case final n?) {
              promptTokens = (promptTokens ?? 0) + n;
            }
            if (delta.completionTokens case final n?) {
              completionTokens = (completionTokens ?? 0) + n;
            }
            reply
              ..reasoning += delta.reasoning
              ..text += delta.text;
            if (reply.thinkingMs == null) {
              final parts = splitThinking(reply.text);
              final thought =
                  reply.reasoning.isNotEmpty || parts.thinking.isNotEmpty;
              if (thought && parts.answer.isNotEmpty) reply.thinkingMs = now;
            }
            // Keeps most of a long reply if Android kills the app.
            if (now - lastSaved > 3000 && chats.contains(chat)) {
              lastSaved = now;
              await _db.putMessage(chat.id, position, reply);
            }
            // Redrawing long Markdown for every token would stutter.
            _paint ??= Timer(const Duration(milliseconds: 50), () {
              _paint = null;
              notifyListeners();
            });
          }
        } on ApiException catch (e) {
          // vLLM answers 400 unless it was started with tool calling on.
          final refused =
              offerTools &&
              (e.statusCode == 400 || e.statusCode == 422) &&
              e.message.toLowerCase().contains('tool');
          if (!refused) rethrow;
          _withoutTools.add(toolKey);
          continue;
        }
        if (calls.isEmpty || cancel.isCancelled) break;

        final made = [
          for (final (i, call) in calls.values.indexed)
            call.id.isEmpty
                ? call.join(ToolCall(id: 'call_${round}_$i'))
                : call,
        ];
        history.add(
          ApiMessage(
            'assistant',
            splitThinking(reply.text.substring(textBefore)).answer,
            toolCalls: made,
          ),
        );
        // Tidy inline thinking now; the next round may think again.
        final parts = splitThinking(reply.text.substring(textBefore));
        reply
          ..reasoning += parts.thinking
          ..text = reply.text.substring(0, textBefore) + parts.answer;
        for (final call in made) {
          final result = runTool(call.name, call.arguments);
          reply.tools.add(ToolStep(call.name, call.arguments, result));
          history.add(ApiMessage('tool', result, toolCallId: call.id));
        }
        notifyListeners();
      }
    } on ApiException catch (e) {
      reply.error = e.message;
    } finally {
      client.close();
      _running = null;
      _cancel = null;
      notifyListeners();
    }

    await _db.addMetric(
      Metric(
        createdAt: DateTime.now(),
        provider: provider.name,
        model: model,
        promptTokens: promptTokens,
        completionTokens: completionTokens,
        firstTokenMs: firstTokenMs,
        totalMs: clock.elapsedMilliseconds,
        outcome: reply.error != null
            ? 'error'
            : cancel.isCancelled
            ? 'stopped'
            : 'done',
      ),
    );
    // The chat may have been deleted while it was being answered.
    if (chats.contains(chat)) {
      await _db.putMessage(chat.id, position, reply);
    }
  }
}
