import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/backup.dart';
import '../platform.dart';
import 'app.dart';
import 'widgets.dart';

const _shortest = 8;

/// Saves everything to one encrypted file.
class BackupPage extends StatefulWidget {
  const BackupPage({super.key});

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  final _password = TextEditingController();
  final _again = TextEditingController();
  bool _visible = false;
  bool _busy = false;
  String? _passwordError;
  String? _againError;

  @override
  void dispose() {
    _password.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _save(BuildContext button) async {
    final password = _password.text;
    setState(() {
      _passwordError = password.length < _shortest
          ? 'Use at least $_shortest characters.'
          : null;
      _againError = password != _again.text
          ? "The passwords don't match."
          : null;
    });
    if (_passwordError != null || _againError != null) return;
    FocusScope.of(context).unfocus();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final state = AppScope.of(context, listen: false);
    // iPads show the menu next to the button.
    final box = button.findRenderObject()! as RenderBox;
    final origin = box.localToGlobal(Offset.zero) & box.size;
    final day = DateTime.now().toIso8601String().substring(0, 10);
    final name = 'open-spark-$day.backup';

    setState(() => _busy = true);
    try {
      if (isDesktop) {
        final place = await getSaveLocation(suggestedName: name);
        if (place == null) return;
        await File(place.path).writeAsBytes(await state.backUp(password));
        messenger.showSnackBar(const SnackBar(content: Text('Backup saved')));
        navigator.pop();
        return;
      }
      final file = File(p.join((await getTemporaryDirectory()).path, name));
      try {
        await file.writeAsBytes(await state.backUp(password));
        final result = await SharePlus.instance.share(
          ShareParams(
            files: [XFile(file.path, mimeType: 'application/octet-stream')],
            sharePositionOrigin: origin,
          ),
        );
        if (result.status == ShareResultStatus.success) navigator.pop();
      } finally {
        // It stays readable for the app that received it: that has a copy.
        if (file.existsSync()) await file.delete();
      }
    } on Exception {
      messenger.showSnackBar(
        const SnackBar(content: Text("The backup couldn't be saved.")),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Back up')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'One encrypted file with your chats, projects, presets, settings, '
            'servers and API keys. Use it to move to a new device.',
          ),
          const SizedBox(height: 24),
          Labeled(
            'Password',
            child: _PasswordField(
              controller: _password,
              error: _passwordError,
              visible: _visible,
              onToggle: () => setState(() => _visible = !_visible),
            ),
          ),
          Labeled(
            'Repeat password',
            child: _PasswordField(
              controller: _again,
              error: _againError,
              visible: _visible,
            ),
          ),
          Builder(
            builder: (button) => FilledButton(
              onPressed: _busy ? null : () => _save(button),
              child: Text(_busy ? 'Encrypting…' : 'Save backup'),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            "Keep the password safe. Without it, nobody can open the backup, "
            'and it cannot be reset.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    ),
  );
}

/// Lets the user pick a backup, then replaces everything with it.
Future<void> restoreBackup(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  final Uint8List bytes;
  try {
    final file = await openFile();
    if (file == null) return;
    bytes = await file.readAsBytes();
    if (!isDesktop) {
      try {
        // The picker's copy.
        await File(file.path).delete();
      } on FileSystemException {
        // The phone clears it later.
      }
    }
  } on Exception {
    messenger.showSnackBar(
      const SnackBar(content: Text("The file couldn't be opened.")),
    );
    return;
  }
  await navigator.push(
    MaterialPageRoute<void>(builder: (_) => RestorePage(bytes)),
  );
}

class RestorePage extends StatefulWidget {
  const RestorePage(this.file, {super.key});

  final Uint8List file;

  @override
  State<RestorePage> createState() => _RestorePageState();
}

class _RestorePageState extends State<RestorePage> {
  final _password = TextEditingController();
  bool _visible = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    if (_busy) return;
    final state = AppScope.of(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final keysSaved = await state.restoreBackup(widget.file, _password.text);
      navigator.popUntil((route) => route.isFirst);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            keysSaved
                ? 'Backup restored'
                : "Backup restored, but this system couldn't store the API "
                      'keys. Enter them again in Settings.',
          ),
        ),
      );
    } on BackupException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on Exception {
      if (mounted) setState(() => _error = "The backup couldn't be restored.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final hasData = state.providers.isNotEmpty || state.chats.isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: const Text('Restore a backup')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              hasData
                  ? 'This replaces all chats, projects, presets, settings and '
                        'servers in the app with those from the backup.'
                  : 'Enter the password that you chose for the backup.',
            ),
            const SizedBox(height: 24),
            Labeled(
              'Password',
              child: _PasswordField(
                controller: _password,
                error: _error,
                visible: _visible,
                onToggle: () => setState(() => _visible = !_visible),
                onDone: _restore,
              ),
            ),
            FilledButton(
              onPressed: _busy || state.isBusy ? null : _restore,
              child: Text(
                _busy
                    ? 'Restoring…'
                    : hasData
                    ? 'Replace and restore'
                    : 'Restore',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PasswordField extends StatelessWidget {
  const _PasswordField({
    required this.controller,
    required this.visible,
    this.error,
    this.onToggle,
    this.onDone,
  });

  final TextEditingController controller;
  final bool visible;
  final String? error;
  final VoidCallback? onToggle;
  final VoidCallback? onDone;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    obscureText: !visible,
    autocorrect: false,
    enableSuggestions: false,
    onSubmitted: (_) => onDone?.call(),
    decoration: InputDecoration(
      errorText: error,
      errorMaxLines: 3,
      suffixIcon: onToggle == null
          ? null
          : IconButton(
              tooltip: visible ? 'Hide password' : 'Show password',
              icon: Icon(
                visible
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
              ),
              onPressed: onToggle,
            ),
    ),
  );
}
