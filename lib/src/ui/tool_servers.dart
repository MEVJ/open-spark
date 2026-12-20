import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../api/openai_client.dart';
import '../data/app_state.dart';
import '../data/models.dart';
import 'app.dart';
import 'provider_form.dart';
import 'widgets.dart';

/// Adds a tool server, or shows its tools.
class ToolServerPage extends StatefulWidget {
  const ToolServerPage({super.key, this.id});

  final String? id;

  @override
  State<ToolServerPage> createState() => _ToolServerPageState();
}

class _ToolServerPageState extends State<ToolServerPage> {
  late String? _id = widget.id;

  /// Model servers that also offer tools.
  List<ToolServer> _found = [];
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final state = AppScope.of(context);
    if (_id case final id?) {
      // Not during the build, as it changes the state.
      Future.microtask(() => state.refreshTools(id));
    } else {
      state.findToolServers().then((found) {
        if (mounted) setState(() => _found = found);
      });
    }
  }

  Future<void> _add(String name, String url, String apiKey) async {
    final server = await AppScope.of(context)
        .saveToolServer(name: name, url: url, apiKey: apiKey);
    if (mounted) setState(() => _id = server.id);
  }

  Future<void> _addFound(ToolServer server) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _add(
        server.name,
        server.url,
        AppScope.of(context).apiKeyOf(server.id),
      );
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final server = state.toolServer(_id);
    return Scaffold(
      appBar: AppBar(
        title: Text(server?.name ?? 'Add tool server'),
        actions: [
          if (server != null)
            IconButton(
              tooltip: 'Remove tool server',
              icon: const Icon(Icons.delete_outline),
              onPressed: () {
                Navigator.pop(context);
                state.deleteToolServer(server.id);
              },
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: server == null
            ? [
                if (_found.isNotEmpty)
                  Section(
                    title: 'Found on your servers',
                    children: [
                      for (final found in _found)
                        ListTile(
                          leading: const Icon(Icons.build_outlined),
                          title: Text(found.name),
                          subtitle: Text(_count(found.tools.length)),
                          trailing: const Icon(Icons.add_rounded),
                          onTap: () => _addFound(found),
                        ),
                    ],
                  ),
                _ToolServerForm(onConnect: _add),
              ]
            : _tools(context, server),
      ),
    );
  }

  List<Widget> _tools(BuildContext context, ToolServer server) {
    final state = AppScope.of(context);
    final colors = Theme.of(context).colorScheme;
    final error = state.toolErrors[server.id];
    return [
      Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 16),
        child: Text(
          server.tools.isEmpty
              ? 'This server has no tools.'
              : 'Tools are off until you turn them on. “Ask first” shows you '
                    'what would be sent to this server.',
          style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
        ),
      ),
      if (server.tools.isNotEmpty)
        Section(
          title: 'Tools',
          children: [
            if (server.tools.length > 1)
              ListTile(
                title: const Text('All tools'),
                trailing: _AccessMenu(
                  value: _shared(server),
                  onChanged: (v) => state.setToolAccess(server.id, v),
                ),
              ),
            for (final tool in server.tools)
              ListTile(
                title: Text(tool.label),
                subtitle: tool.description.isEmpty
                    ? null
                    : Text(
                        tool.description,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                trailing: _AccessMenu(
                  value: server.accessOf(tool),
                  onChanged: (v) => state.setToolAccess(server.id, v, tool),
                ),
              ),
          ],
        ),
      Section(
        children: [
          ListTile(
            leading: Icon(
              error == null ? Icons.link_rounded : Icons.cloud_off_outlined,
            ),
            title: const Text('Address and key'),
            subtitle: Text(
              error ?? server.url,
              style: error == null ? null : TextStyle(color: colors.error),
            ),
            trailing: Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: colors.onSurfaceVariant,
            ),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => _ConnectionPage(server)),
            ),
          ),
        ],
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Done'),
      ),
    ];
  }

  /// The setting that all tools have in common, if any.
  static ToolAccess? _shared(ToolServer server) {
    final values = {for (final t in server.tools) server.accessOf(t)};
    return values.length == 1 ? values.single : null;
  }
}

/// Changes a saved server's address, key or name.
class _ConnectionPage extends StatelessWidget {
  const _ConnectionPage(this.server);

  final ToolServer server;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Address and key')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _ToolServerForm(
          server: server,
          onConnect: (name, url, apiKey) async {
            await AppScope.of(context).saveToolServer(
              id: server.id,
              name: name,
              url: url,
              apiKey: apiKey,
            );
            if (context.mounted) Navigator.pop(context);
          },
        ),
      ],
    ),
  );
}

class _ToolServerForm extends StatelessWidget {
  const _ToolServerForm({this.server, required this.onConnect});

  final ToolServer? server;
  final Future<void> Function(String name, String url, String apiKey) onConnect;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: ConnectForm(
      url: server?.url ?? '',
      name: server?.name ?? '',
      apiKey: server == null ? '' : AppScope.of(context).apiKeyOf(server!.id),
      hint: 'http://192.168.1.10:3000',
      nameHint: "The server's own name",
      note:
          'Works with MCP servers and gateways that have a web address. The '
          'app finds the path and the tools by itself.',
      onConnect: onConnect,
    ),
  );
}

String _count(int n) => n == 1 ? '1 tool' : '$n tools';

/// Describes a server in the settings list.
String toolServerStatus(ToolServer server) =>
    '${server.toolsOn} of ${_count(server.tools.length)} on';

class _AccessMenu extends StatelessWidget {
  const _AccessMenu({required this.value, required this.onChanged});

  final ToolAccess? value;
  final ValueChanged<ToolAccess> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonHideUnderline(
    child: DropdownButton<ToolAccess>(
      value: value,
      hint: const Text('Mixed'),
      borderRadius: BorderRadius.circular(12),
      style: Theme.of(context).textTheme.titleSmall?.copyWith(fontSize: 14),
      items: [
        for (final access in ToolAccess.values)
          DropdownMenuItem(value: access, child: Text(access.label)),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    ),
  );
}

/// Asks the user whether the model may use a tool, and shows exactly what
/// would be sent.
class ToolRequestCard extends StatelessWidget {
  const ToolRequestCard(this.request, {super.key});

  final ToolRequest request;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final ToolRequest(:server, :tool, :arguments) = request;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.primary),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Allow ${tool.label}?', style: theme.textTheme.titleSmall),
          const SizedBox(height: 2),
          Text(
            'This is sent to ${server.name} (${Uri.parse(server.url).host}). '
            '“Allow for this reply” also covers its other tools set to '
            '“Ask first”.',
            style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
          ),
          if (arguments.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 10),
              constraints: const BoxConstraints(maxHeight: 140),
              decoration: BoxDecoration(
                color: colors.surfaceContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: SingleChildScrollView(
                primary: false,
                padding: const EdgeInsets.all(10),
                child: SelectableText(
                  const JsonEncoder.withIndent('  ').convert(arguments),
                  style: const TextStyle(fontSize: 13, height: 1.4),
                ),
              ),
            ),
          const SizedBox(height: 10),
          OverflowBar(
            alignment: MainAxisAlignment.end,
            overflowAlignment: OverflowBarAlignment.end,
            spacing: 8,
            children: [
              TextButton(
                onPressed: () => state.answerTool(false),
                child: const Text("Don't allow"),
              ),
              TextButton(
                onPressed: () => state.answerTool(true),
                child: const Text('Allow once'),
              ),
              FilledButton(
                onPressed: () => state.answerTool(true, forReply: true),
                child: const Text('Allow for this reply'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
