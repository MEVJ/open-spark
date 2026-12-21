import 'package:material_ui/material_ui.dart';

import '../api/openai_client.dart';
import '../data/models.dart';
import 'app.dart';
import 'app_lock.dart';
import 'backup_page.dart';
import 'widgets.dart';

class OnboardingPage extends StatelessWidget {
  const OnboardingPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(24),
              children: [
                const AppMark(size: 52),
                const SizedBox(height: 24),
                Text(
                  'Connect your model',
                  style: theme.textTheme.headlineMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  'Chats are saved on this device. The app only talks to the '
                  'servers you add.',
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 32),
                const ProviderForm(
                  // So that the chats are protected from the start.
                  extra: Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: AppLockSwitch(contentPadding: EdgeInsets.zero),
                  ),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => restoreBackup(context),
                  child: const Text('Restore a backup'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ProviderPage extends StatelessWidget {
  const ProviderPage({super.key, this.provider});

  final ProviderConfig? provider;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(provider == null ? 'Add server' : 'Edit server'),
      actions: [
        if (provider case final p?)
          IconButton(
            tooltip: 'Remove server',
            icon: const Icon(Icons.delete_outline),
            onPressed: () {
              final state = AppScope.of(context);
              Navigator.pop(context);
              state.deleteProvider(p);
            },
          ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        ProviderForm(provider: provider, onSaved: () => Navigator.pop(context)),
      ],
    ),
  );
}

class ProviderForm extends StatelessWidget {
  const ProviderForm({super.key, this.provider, this.onSaved, this.extra});

  final ProviderConfig? provider;
  final VoidCallback? onSaved;
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return ConnectForm(
      url: provider?.url ?? '',
      name: provider?.name ?? '',
      apiKey: provider == null ? '' : state.apiKeyOf(provider!.id),
      hint: 'http://192.168.1.10:8000',
      nameHint: 'My server',
      note: 'Works with any OpenAI-compatible server.',
      extra: extra,
      onConnect: (name, url, apiKey) async {
        await state.saveProvider(
          id: provider?.id,
          name: name,
          url: url,
          apiKey: apiKey,
        );
        onSaved?.call();
      },
    );
  }
}

/// Asks for a server's address and key, and shows why connecting failed.
class ConnectForm extends StatefulWidget {
  const ConnectForm({
    super.key,
    required this.url,
    required this.name,
    required this.apiKey,
    required this.hint,
    required this.nameHint,
    required this.note,
    required this.onConnect,
    this.extra,
  });

  final String url;
  final String name;
  final String apiKey;
  final String hint;
  final String nameHint;
  final String note;
  final Future<void> Function(String name, String url, String apiKey) onConnect;

  /// Shown above the button.
  final Widget? extra;

  @override
  State<ConnectForm> createState() => _ConnectFormState();
}

class _ConnectFormState extends State<ConnectForm> {
  late final _url = TextEditingController(text: widget.url);
  late final _name = TextEditingController(text: widget.name);
  late final _key = TextEditingController(text: widget.apiKey);
  bool _hideKey = true;
  bool _connecting = false;
  String? _error;

  @override
  void dispose() {
    _url.dispose();
    _name.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    setState(() {
      _connecting = true;
      _error = null;
    });
    String? error;
    try {
      await widget.onConnect(_name.text, _url.text, _key.text);
    } on ApiException catch (e) {
      error = e.message;
    } on FormatException catch (e) {
      error = e.message;
    }
    if (!mounted) return;
    setState(() {
      _connecting = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Labeled(
          'Server URL',
          child: TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: InputDecoration(hintText: widget.hint),
          ),
        ),
        Labeled(
          'API key',
          note: 'Optional',
          child: TextField(
            controller: _key,
            obscureText: _hideKey,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              suffixIcon: IconButton(
                tooltip: _hideKey ? 'Show key' : 'Hide key',
                icon: Icon(
                  _hideKey
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  size: 20,
                ),
                onPressed: () => setState(() => _hideKey = !_hideKey),
              ),
            ),
          ),
        ),
        Labeled(
          'Name',
          note: 'Optional',
          child: TextField(
            controller: _name,
            decoration: InputDecoration(hintText: widget.nameHint),
          ),
        ),
        ?widget.extra,
        if (_error case final error?) ...[
          Text(error, style: TextStyle(color: colors.error)),
        ],
        const SizedBox(height: 6),
        FilledButton(
          onPressed: _connecting ? null : _connect,
          child: Text(_connecting ? 'Connecting…' : 'Connect'),
        ),
        const SizedBox(height: 12),
        Text(
          widget.note,
          style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
        ),
      ],
    );
  }
}
