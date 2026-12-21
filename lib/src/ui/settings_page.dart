import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/models.dart';
import 'app.dart';
import 'app_lock.dart';
import 'backup_page.dart';
import 'memory_page.dart';
import 'presets.dart';
import 'provider_form.dart';
import 'tool_servers.dart';
import 'widgets.dart';

const _reportUrl = 'https://github.com/MEVJ/open-spark/issues';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final quiet = Theme.of(context).colorScheme.onSurfaceVariant;
    final arrow = Icon(Icons.chevron_right_rounded, size: 20, color: quiet);

    void open(Widget page) =>
        Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Section(
            title: 'Servers',
            children: [
              for (final p in state.providers)
                ListTile(
                  leading: Icon(
                    state.modelErrors.containsKey(p.id)
                        ? Icons.cloud_off_outlined
                        : Icons.dns_outlined,
                  ),
                  title: Text(p.name),
                  subtitle: Text(state.modelErrors[p.id] ?? p.url),
                  trailing: arrow,
                  onTap: () => open(ProviderPage(provider: p)),
                ),
              ListTile(
                leading: const Icon(Icons.add_rounded),
                title: const Text('Add server'),
                onTap: () => open(const ProviderPage()),
              ),
            ],
          ),
          Section(
            title: 'About you',
            children: [
              ListTile(
                leading: const Icon(Icons.psychology_outlined),
                title: const Text('Memory'),
                subtitle: Text(
                  memoryStatus(state.memory),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: arrow,
                onTap: () => open(const MemoryPage()),
              ),
            ],
          ),
          Section(
            title: 'Presets',
            children: [
              for (final p in state.presets)
                ListTile(
                  leading: const Icon(Icons.tune_rounded),
                  title: Text(p.name),
                  trailing: arrow,
                  onTap: () => open(PresetPage(preset: p)),
                ),
              ListTile(
                leading: const Icon(Icons.add_rounded),
                title: const Text('New preset'),
                onTap: () => open(const PresetPage()),
              ),
            ],
          ),
          Section(
            title: 'Appearance',
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  spacing: 8,
                  children: [
                    for (final (mode, label, icon) in const [
                      (ThemeMode.system, 'Device', Icons.devices_rounded),
                      (ThemeMode.light, 'Light', Icons.light_mode_outlined),
                      (ThemeMode.dark, 'Dark', Icons.dark_mode_outlined),
                    ])
                      Expanded(
                        child: PickTile(
                          label: label,
                          icon: icon,
                          selected: state.themeMode == mode,
                          onTap: () => state.setThemeMode(mode),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          Section(
            title: 'Tools',
            children: [
              if (state.toolsUnsupported)
                const ListTile(
                  leading: Icon(Icons.info_outline_rounded),
                  title: Text(
                    "The current model's server doesn't accept tools. Tool "
                    'calling may be turned off there.',
                  ),
                ),
              SwitchListTile(
                secondary: const Icon(Icons.calculate_outlined),
                title: const Text('Calculator, date and time'),
                subtitle: const Text('They run on this device.'),
                value: state.builtInToolsOn,
                onChanged: state.setBuiltInTools,
              ),
              for (final server in state.toolServers)
                ListTile(
                  leading: Icon(
                    state.toolErrors.containsKey(server.id)
                        ? Icons.cloud_off_outlined
                        : Icons.build_outlined,
                  ),
                  title: Text(server.name),
                  subtitle: Text(
                    state.toolErrors[server.id] ?? toolServerStatus(server),
                  ),
                  trailing: arrow,
                  onTap: () => open(ToolServerPage(id: server.id)),
                ),
              ListTile(
                leading: const Icon(Icons.add_rounded),
                title: const Text('Add tool server'),
                subtitle: const Text('Web search, files and more, through MCP'),
                onTap: () => open(const ToolServerPage()),
              ),
            ],
          ),
          Section(
            title: 'Data',
            children: [
              ListTile(
                leading: const Icon(Icons.insights_outlined),
                title: const Text('Usage'),
                subtitle: const Text('Tokens and speed for each model'),
                trailing: arrow,
                onTap: () => open(const UsagePage()),
              ),
              const AppLockSwitch(),
              ListTile(
                leading: const Icon(Icons.archive_outlined),
                title: const Text('Back up'),
                subtitle: const Text('One encrypted file with everything'),
                trailing: arrow,
                onTap: () => open(const BackupPage()),
              ),
              ListTile(
                leading: const Icon(Icons.settings_backup_restore_rounded),
                title: const Text('Restore a backup'),
                trailing: arrow,
                onTap: () => restoreBackup(context),
              ),
              ListTile(
                leading: const Icon(Icons.shield_outlined),
                title: const Text('Privacy'),
                subtitle: Text(
                  'No analytics. Chats, files and usage are saved only on this '
                  'device. Chats that you don\'t pin are deleted after '
                  '${AppDatabase.retention.inDays} days without activity.',
                ),
              ),
            ],
          ),
          Section(
            title: 'Help',
            children: [
              ListTile(
                leading: const Icon(Icons.flag_outlined),
                title: const Text('Report a reply or a problem'),
                subtitle: const Text(
                  'Replies are made by AI and can be wrong or unsuitable. Tap '
                  'to copy the address for reports: $_reportUrl',
                ),
                trailing: const Icon(Icons.copy_rounded, size: 20),
                onTap: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  await Clipboard.setData(
                    const ClipboardData(text: _reportUrl),
                  );
                  messenger.showSnackBar(
                    const SnackBar(content: Text('Address copied')),
                  );
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class UsagePage extends StatefulWidget {
  const UsagePage({super.key});

  @override
  State<UsagePage> createState() => _UsagePageState();
}

class _UsagePageState extends State<UsagePage> {
  List<ModelUsage>? _usage;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  Future<void> _load() async {
    final usage = await AppScope.of(context).usage();
    if (mounted) setState(() => _usage = usage);
  }

  @override
  Widget build(BuildContext context) {
    final usage = _usage;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Usage, last 30 days'),
        actions: [
          if (usage != null && usage.isNotEmpty)
            IconButton(
              tooltip: 'Clear usage',
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                await AppScope.of(context).clearMetrics();
                await _load();
              },
            ),
        ],
      ),
      body: usage == null
          ? const SizedBox.shrink()
          : usage.isEmpty
          ? const Center(child: Text('Usage appears after your first chat.'))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [for (final u in usage) _UsageCard(u)],
            ),
    );
  }
}

class _UsageCard extends StatelessWidget {
  const _UsageCard(this.usage);

  final ModelUsage usage;

  static String _count(int n) => n >= 1000000
      ? '${(n / 1000000).toStringAsFixed(1)}M'
      : n >= 10000
      ? '${(n / 1000).toStringAsFixed(1)}K'
      : '$n';

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final grey = theme.colorScheme.onSurfaceVariant;
    final rows = {
      'Replies': '${usage.replies}',
      'Tokens sent': _count(usage.promptTokens),
      'Tokens received': _count(usage.completionTokens),
      if (usage.tokensPerSecond case final speed?)
        'Average speed': '${speed.toStringAsFixed(1)} tokens/s',
      if (usage.firstTokenMs case final ms?)
        'Average wait for first token': '${(ms / 1000).toStringAsFixed(1)} s',
      if (usage.errors > 0) 'Errors': '${usage.errors}',
    };
    return Section(
      title: usage.provider,
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                state.modelName(
                  state.providers
                      .where((p) => p.name == usage.provider)
                      .firstOrNull
                      ?.id,
                  usage.model,
                ),
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 10),
              for (final MapEntry(:key, :value) in rows.entries)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(key, style: TextStyle(color: grey)),
                      ),
                      Text(
                        value,
                        style: const TextStyle(
                          fontWeight: FontWeight.w500,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
