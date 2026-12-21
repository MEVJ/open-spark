import 'dart:io';

import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../data/shared.dart';
import 'app.dart';
import 'widgets.dart';

/// Away for longer than this locks the app again. Choosing a photo or copying
/// something from another app takes less.
const _grace = Duration(minutes: 1);

enum _Result { unlocked, failed, unprotected }

/// Whether the device can recognise its user by face, finger or code.
final Future<bool> _canLock = () async {
  if (Platform.isLinux) return false;
  try {
    if (Platform.isAndroid &&
        await appChannel.invokeMethod<bool>('canLock') != true) {
      return false;
    }
    return await LocalAuthentication().isDeviceSupported();
  } on PlatformException {
    return false;
  } on LocalAuthException {
    return false;
  }
}();

Future<_Result> _recognise(String reason) async {
  try {
    final ok = await LocalAuthentication().authenticate(
      localizedReason: reason,
      sensitiveTransaction: false,
      persistAcrossBackgrounding: true,
    );
    return ok ? _Result.unlocked : _Result.failed;
  } on LocalAuthException catch (e) {
    return e.code == LocalAuthExceptionCode.noCredentialsSet
        ? _Result.unprotected
        : _Result.failed;
  } on PlatformException {
    return _Result.failed;
  }
}

/// Covers the whole app until the device has recognised its user.
class LockGate extends StatefulWidget {
  const LockGate({super.key, required this.child});

  final Widget child;

  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> {
  late final AppLifecycleListener _lifecycle;
  bool _started = false;
  bool _locked = false;
  bool _asking = false;

  /// Hides the chats in the list of open apps on iPhones.
  bool _covered = false;
  bool? _hiddenInRecents;
  DateTime? _away;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onInactive: () {
        if (Platform.isIOS) setState(() => _covered = true);
      },
      onHide: () {
        // The device's own unlock screen can hide the app as well.
        if (!_asking) _away = DateTime.now();
      },
      onResume: () {
        final away = _away;
        _away = null;
        final isLong =
            away != null && DateTime.now().difference(away).abs() > _grace;
        setState(() {
          _covered = false;
          if (isLong && _isOn) _locked = true;
        });
        // Not after a cancelled request, which would come back forever.
        if (_locked && away != null) _unlock();
      },
    );
  }

  bool get _isOn => AppScope.of(context, listen: false).appLock;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isOn = AppScope.of(context).appLock;
    if (!_started) {
      _started = true;
      _locked = isOn;
      if (isOn) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
      }
    }
    if (Platform.isAndroid && _hiddenInRecents != isOn) {
      _hiddenInRecents = isOn;
      appChannel.invokeMethod<void>('hideInRecents', isOn);
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    if (_asking || !_locked || !mounted) return;
    _asking = true;
    final state = AppScope.of(context, listen: false);
    final result = await _recognise('Unlock Open Spark');
    _asking = false;
    if (!mounted || result == _Result.failed) return;
    // Removing the device's own lock needed its code, so nothing is gained by
    // keeping the user out.
    if (result == _Result.unprotected) state.setAppLock(false);
    setState(() => _locked = false);
  }

  @override
  Widget build(BuildContext context) {
    final isOn = AppScope.of(context).appLock;
    final hide = isOn && (_locked || _covered);
    return Stack(
      children: [
        // Kept, so that nothing typed is lost.
        Offstage(
          offstage: hide,
          child: ExcludeFocus(excluding: hide, child: widget.child),
        ),
        if (hide)
          Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 24,
                children: [
                  const AppMark(size: 56),
                  if (_locked) ...[
                    Text(
                      'Open Spark is locked',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    FilledButton(
                      onPressed: _unlock,
                      child: const Text('Unlock'),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Only shown on devices that can recognise their user.
class AppLockSwitch extends StatelessWidget {
  const AppLockSwitch({super.key, this.contentPadding});

  final EdgeInsets? contentPadding;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return FutureBuilder(
      future: _canLock,
      builder: (context, can) => can.data != true && !state.appLock
          ? const SizedBox.shrink()
          : SwitchListTile(
              contentPadding: contentPadding,
              secondary: const Icon(Icons.lock_outline_rounded),
              title: const Text('App lock'),
              subtitle: const Text(
                "Asks for your face, fingerprint or the device's code.",
              ),
              value: state.appLock,
              onChanged: (value) async {
                final messenger = ScaffoldMessenger.of(context);
                final result = await _recognise(
                  value ? 'Turn on App lock' : 'Turn off App lock',
                );
                if (result == _Result.unlocked) {
                  state.setAppLock(value);
                } else if (result == _Result.unprotected) {
                  messenger.showSnackBar(
                    const SnackBar(
                      content: Text('Set a screen lock on this device first.'),
                    ),
                  );
                }
              },
            ),
    );
  }
}
