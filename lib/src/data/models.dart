import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import '../api/mcp_client.dart';
import '../api/model_card.dart';

typedef Json = Map<String, Object?>;

int _lastId = 0;

/// The time, or one more than the last id if the clock hasn't moved on.
String newId() {
  final now = DateTime.now().microsecondsSinceEpoch;
  _lastId = now > _lastId ? now : _lastId + 1;
  return _lastId.toRadixString(36);
}

/// A server. Its API key is kept apart, in the phone's secure storage.
class ProviderConfig {
  const ProviderConfig({
    required this.id,
    required this.name,
    required this.url,
  });

  final String id;
  final String name;
  final String url;

  Json toJson() => {'id': id, 'name': name, 'url': url};

  factory ProviderConfig.fromJson(Json j) => ProviderConfig(
    id: j['id'] as String,
    name: j['name'] as String,
    url: j['url'] as String,
  );
}

/// Whether the model may use a tool.
enum ToolAccess {
  off('Off'),
  ask('Ask first'),
  always('Always');

  const ToolAccess(this.label);

  final String label;
}

/// An MCP server with tools. Its key is kept in the phone's secure storage.
class ToolServer {
  const ToolServer({
    required this.id,
    required this.name,
    required this.url,
    this.tools = const [],
    this.access = const {},
  });

  final String id;
  final String name;
  final String url;

  /// What the server offered last time.
  final List<McpTool> tools;

  /// By tool name. Tools that are missing here are off.
  final Map<String, ToolAccess> access;

  /// Tools that change something always ask, whatever was chosen before.
  ToolAccess accessOf(McpTool tool) {
    final value = access[tool.name] ?? ToolAccess.off;
    return tool.changesThings && value == ToolAccess.always
        ? ToolAccess.ask
        : value;
  }

  int get toolsOn => tools.where((t) => accessOf(t) != ToolAccess.off).length;

  ToolServer withAccess(Map<String, ToolAccess> access) =>
      ToolServer(id: id, name: name, url: url, tools: tools, access: access);

  /// Takes over a new list of tools. New ones start off, and one that changed
  /// has to ask again, because the user agreed to something else.
  ToolServer withTools(List<McpTool> found) {
    final known = {for (final t in tools) t.name: jsonEncode(t)};
    return ToolServer(
      id: id,
      name: name,
      url: url,
      tools: found,
      access: {
        for (final t in found)
          if (access[t.name] case final value? when value != ToolAccess.off)
            t.name: known[t.name] == jsonEncode(t) ? value : ToolAccess.ask,
      },
    );
  }

  Json toJson() => {
    'id': id,
    'name': name,
    'url': url,
    'tools': tools,
    'access': access.map((tool, value) => MapEntry(tool, value.name)),
  };

  factory ToolServer.fromJson(Json j) => ToolServer(
    id: j['id'] as String,
    name: j['name'] as String,
    url: j['url'] as String,
    tools: [for (final t in j['tools'] as List) ?McpTool.parse(t)],
    access: {
      for (final MapEntry(:key, :value) in (j['access'] as Map).entries)
        key as String: ToolAccess.values.asNameMap()[value] ?? ToolAccess.off,
    },
  );
}

/// Which model answers, and how hard it thinks.
class Selection {
  const Selection({this.providerId, this.model, this.effort = Effort.auto});

  final String? providerId;
  final String? model;
  final Effort effort;

  Json toJson() => {
    'providerId': providerId,
    'model': model,
    'effort': effort.name,
  };

  factory Selection.fromJson(Json j) => Selection(
    providerId: j['providerId'] as String?,
    model: j['model'] as String?,
    effort: Effort.parse(j['effort']),
  );
}

/// One of a preset's prompts, which run one after another.
class PresetStep {
  const PresetStep({this.title = '', required this.prompt});

  final String title;
  final String prompt;

  Json toJson() => {'title': title, 'prompt': prompt};

  factory PresetStep.fromJson(Json j) => PresetStep(
    title: j['title'] as String? ?? '',
    prompt: j['prompt'] as String,
  );
}

/// Servers accept up to 2, but above this long replies turn into nonsense.
const maxTemperature = 1.2;

/// A saved way of working: instructions and steps, plus optionally a model and
/// effort.
class Preset {
  const Preset({
    required this.id,
    required this.name,
    this.instructions = '',
    this.steps = const [],
    this.temperature,
    this.selection,
  });

  final String id;
  final String name;
  final String instructions;

  /// Run once in a chat, with the next message. Empty for ordinary replies.
  final List<PresetStep> steps;
  final double? temperature;

  /// Null keeps whatever model is in use.
  final Selection? selection;

  Json toJson() => {
    'id': id,
    'name': name,
    'instructions': instructions,
    'steps': [for (final s in steps) s.toJson()],
    'temperature': temperature,
    'selection': selection?.toJson(),
  };

  factory Preset.fromJson(Json j) => Preset(
    id: j['id'] as String,
    name: j['name'] as String,
    instructions: j['instructions'] as String? ?? '',
    steps: [
      for (final s in j['steps'] as List? ?? const [])
        PresetStep.fromJson((s as Map).cast()),
    ],
    // Earlier versions allowed more.
    temperature: switch (j['temperature']) {
      final num t => min(t.toDouble(), maxTemperature),
      _ => null,
    },
    selection: j['selection'] is Map
        ? Selection.fromJson((j['selection'] as Map).cast())
        : null,
  );
}

/// Chats that share instructions and files.
class Project {
  const Project({required this.id, required this.name, this.instructions = ''});

  final String id;
  final String name;
  final String instructions;

  Json toRow() => {'id': id, 'name': name, 'instructions': instructions};

  factory Project.fromRow(Json r) => Project(
    id: r['id'] as String,
    name: r['name'] as String,
    instructions: r['instructions'] as String,
  );
}

/// A file in a project, kept as text so that it can be searched.
class ProjectFile {
  const ProjectFile({
    required this.id,
    required this.name,
    required this.length,
    this.pages,
  });

  final String id;
  final String name;

  /// Characters of text.
  final int length;

  /// Pages that the model read, for PDFs.
  final int? pages;

  factory ProjectFile.fromRow(Json r) => ProjectFile(
    id: r['id'] as String,
    name: r['name'] as String,
    length: r['length'] as int,
    pages: r['pages'] as int?,
  );
}

/// The name under which a reply lists the project files it was given.
const projectFilesStep = 'Project files';

/// A tool the model used while answering, and what came back.
class ToolStep {
  const ToolStep(this.name, this.arguments, this.result);

  final String name;
  final String arguments;
  final String result;
}

/// A photo or document sent with a message, ready for the model: either
/// images (a photo, or the pages of a PDF) or text.
class Attachment {
  const Attachment({
    required this.name,
    this.images = const [],
    this.text,
    this.pageCount,
  });

  /// Keeps roughly the first 60,000 words of a long file.
  factory Attachment.text(String name, String text) => Attachment(
    name: name,
    text: text.length > maxText
        ? '${text.substring(0, maxText)}\n[The rest of the file was cut off.]'
        : text,
  );

  static const maxText = 400000;

  final String name;
  final List<Uint8List> images;
  final String? text;

  /// Pages in the original PDF, which may be more than [images].
  final int? pageCount;

  bool get isPhoto => text == null && pageCount == null;

  String get description => switch (pageCount) {
    final n? when n > images.length => 'First ${images.length} of $n pages',
    1 => '1 page',
    final n? => '$n pages',
    null => isPhoto ? 'Photo' : 'Document',
  };

  /// What the model reads besides the images.
  String get prompt => switch (text) {
    final text? => '<document name="$name">\n$text\n</document>',
    null when isPhoto => '',
    null =>
      'The document "$name" is attached as one image per page '
          '(${description.toLowerCase()}).',
  };
}

class Message {
  Message({
    required this.isUser,
    this.text = '',
    this.reasoning = '',
    this.thinkingMs,
    this.error,
    List<ToolStep>? tools,
    this.attachments = const [],
    this.step,
    this.contextTokens,
  }) : tools = tools ?? [];

  final bool isUser;
  String text;

  /// Thinking the server sent in its own field.
  String reasoning;
  int? thinkingMs;
  String? error;
  final List<ToolStep> tools;
  List<Attachment> attachments;

  /// Set if a preset sent this message and not the user: 'Step 1 of 3: Plan'.
  final String? step;

  /// About how much of the context the chat takes up to and with this reply.
  int? contextTokens;

  Json toRow() => {
    'is_user': isUser ? 1 : 0,
    'text': text,
    'reasoning': reasoning,
    'thinking_ms': thinkingMs,
    'error': error,
    'step': step,
    'context_tokens': contextTokens,
    'tools': jsonEncode([
      for (final t in tools) [t.name, t.arguments, t.result],
    ]),
  };

  factory Message.fromRow(Json r) => Message(
    isUser: r['is_user'] == 1,
    text: r['text'] as String,
    reasoning: r['reasoning'] as String,
    thinkingMs: r['thinking_ms'] as int?,
    error: r['error'] as String?,
    step: r['step'] as String?,
    contextTokens: r['context_tokens'] as int?,
    tools: [
      for (final t in jsonDecode(r['tools'] as String) as List)
        ToolStep(t[0] as String, t[1] as String, t[2] as String),
    ],
  );
}

class Chat {
  Chat({
    required this.id,
    required this.title,
    required this.updatedAt,
    this.messages,
    this.selection = const Selection(),
    this.presetId,
    this.projectId,
    this.isPinned = false,
    this.summary,
    this.summarized = 0,
    this.usesMemory = true,
  });

  final String id;
  String title;
  DateTime updatedAt;

  /// Null until the chat is opened.
  List<Message>? messages;
  Selection selection;
  String? presetId;
  String? projectId;

  /// Pinned chats stay on top and are never cleaned up.
  bool isPinned;

  /// What the model gets instead of the first [summarized] messages.
  String? summary;
  int summarized;

  /// Whether the model learns what the person saved about themselves.
  bool usesMemory;

  Json toRow() => {
    'id': id,
    'title': title,
    'updated_at': updatedAt.millisecondsSinceEpoch,
    'provider_id': selection.providerId,
    'model': selection.model,
    'effort': selection.effort.name,
    'preset_id': presetId,
    'project_id': projectId,
    'pinned': isPinned ? 1 : 0,
    'summary': summary,
    'summarized': summarized,
    'memory': usesMemory ? 1 : 0,
  };

  factory Chat.fromRow(Json r) => Chat(
    id: r['id'] as String,
    title: r['title'] as String,
    updatedAt: DateTime.fromMillisecondsSinceEpoch(r['updated_at'] as int),
    selection: Selection(
      providerId: r['provider_id'] as String?,
      model: r['model'] as String?,
      effort: Effort.parse(r['effort']),
    ),
    presetId: r['preset_id'] as String?,
    projectId: r['project_id'] as String?,
    isPinned: r['pinned'] == 1,
    summary: r['summary'] as String?,
    summarized: r['summarized'] as int,
    usesMemory: r['memory'] != 0,
  );
}

/// How one reply went. Kept on the device only.
class Metric {
  const Metric({
    required this.createdAt,
    required this.provider,
    required this.model,
    required this.totalMs,
    required this.outcome,
    this.promptTokens,
    this.completionTokens,
    this.firstTokenMs,
  });

  final DateTime createdAt;
  final String provider;
  final String model;
  final int totalMs;

  /// `done`, `stopped` or `error`.
  final String outcome;
  final int? promptTokens;
  final int? completionTokens;
  final int? firstTokenMs;

  Json toRow() => {
    'created_at': createdAt.millisecondsSinceEpoch,
    'provider': provider,
    'model': model,
    'prompt_tokens': promptTokens,
    'completion_tokens': completionTokens,
    'first_token_ms': firstTokenMs,
    'total_ms': totalMs,
    'outcome': outcome,
  };
}

/// Metrics for one model, added up.
class ModelUsage {
  const ModelUsage({
    required this.provider,
    required this.model,
    required this.replies,
    required this.promptTokens,
    required this.completionTokens,
    required this.errors,
    this.firstTokenMs,
    this.tokensPerSecond,
  });

  final String provider;
  final String model;
  final int replies;
  final int promptTokens;
  final int completionTokens;
  final int errors;
  final double? firstTokenMs;
  final double? tokensPerSecond;

  factory ModelUsage.fromRow(Json r) => ModelUsage(
    provider: r['provider'] as String,
    model: r['model'] as String,
    replies: r['replies'] as int,
    promptTokens: r['prompt_tokens'] as int,
    completionTokens: r['completion_tokens'] as int,
    errors: r['errors'] as int,
    firstTokenMs: (r['first_token_ms'] as num?)?.toDouble(),
    tokensPerSecond: (r['tokens_per_second'] as num?)?.toDouble(),
  );
}
