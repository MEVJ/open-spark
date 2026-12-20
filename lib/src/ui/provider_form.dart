import 'package:material_ui/material_ui.dart';

import '../api/openai_client.dart';
import '../data/models.dart';
import 'app.dart';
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
                const ProviderForm(),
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

class ProviderForm extends StatefulWidget {
  const ProviderForm({super.key, this.provider, this.onSaved});

  final ProviderConfig? provider;
  final VoidCallback? onSaved;

  @override
  State<ProviderForm> createState() => _ProviderFormState();
}

class _ProviderFormState extends State<ProviderForm> {
  late final _url = TextEditingController(text: widget.provider?.url);
  late final _name = TextEditingController(text: widget.provider?.name);
  final _key = TextEditingController();
  bool _hideKey = true;
  bool _connecting = false;
  bool _loadedKey = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loadedKey) return;
    _loadedKey = true;
    if (widget.provider case final p?) {
      _key.text = AppScope.of(context).apiKeyOf(p.id);
    }
  }

  @override
  void dispose() {
    _url.dispose();
    _name.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final state = AppScope.of(context);
    setState(() {
      _connecting = true;
      _error = null;
    });
    String? error;
    try {
      await state.saveProvider(
        id: widget.provider?.id,
        name: _name.text,
        url: _url.text,
        apiKey: _key.text,
      );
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
    if (error == null) widget.onSaved?.call();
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
            decoration: const InputDecoration(
              hintText: 'http://192.168.1.10:8000',
            ),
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
            decoration: const InputDecoration(hintText: 'My server'),
          ),
        ),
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
          'Works with vLLM, Ollama and other OpenAI-compatible servers.',
          style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
        ),
      ],
    );
  }
}
