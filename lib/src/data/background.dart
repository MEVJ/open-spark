import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'app_state.dart';
import 'models.dart';
import 'question.dart';

/// Tells the phone when the model is at work, so a reply goes on while the
/// screen is locked or another app is open. Android allows hours, iPhones about
/// half a minute. Computers don't pause apps.
class BackgroundRunner {
  BackgroundRunner(this._state) {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'stop') _stop();
    });
    _lifecycle = AppLifecycleListener(
      onHide: () => _isHidden = true,
      onShow: () {
        _isHidden = false;
        _channel.invokeMethod<void>('seen');
      },
    );
    _state.addListener(_update);
  }

  static const _channel = MethodChannel('open_spark/background');

  final AppState _state;

  /// Also stops what this doesn't know about.
  void Function()? onStop;
  AppLifecycleListener? _lifecycle;
  Timer? _asking;
  bool _isHidden = false;
  bool _wasStopped = false;

  /// What the notification says, or null while nothing runs.
  String? _shown;

  /// The chat that was last answered.
  Chat? _chat;

  void _update() {
    // Between two steps of a preset.
    if (_state.isBusy && _state.running == null && !_state.isCompacting) return;
    final text = workInProgress(_state);
    if (text == _shown) return;
    final before = _shown;
    _shown = text;
    if (text == null) {
      _asking?.cancel();
      _channel.invokeMethod<void>('end');
      final last = _chat?.messages?.lastOrNull;
      _chat = null;
      if (last != null && !_wasStopped) {
        _alert(
          last.error != null
              ? 'The answer stopped early'
              : questionOf(last) != null
              ? 'Your model has a question'
              : 'Your answer is ready',
        );
      }
      return;
    }
    if (before == null) {
      _wasStopped = false;
      // Short replies don't need a notification, so don't ask for them.
      _asking = Timer(const Duration(seconds: 10), () {
        if (!_isHidden) _channel.invokeMethod<void>('ask');
      });
    }
    _chat = _state.running ?? _chat;
    _channel.invokeMethod<void>('start', text);
    if (_state.toolRequest != null) _alert('A tool needs your permission');
  }

  void _alert(String text) {
    if (_isHidden) _channel.invokeMethod<void>('alert', text);
  }

  void _stop() {
    _wasStopped = true;
    onStop?.call();
    _state.stop();
    _state.reading?.cancel.cancel();
  }

  void dispose() {
    _state.removeListener(_update);
    _lifecycle?.dispose();
    _asking?.cancel();
  }
}

/// Says what the model is doing, without anything from the chat. Null if it
/// does nothing.
String? workInProgress(AppState state) {
  if (state.toolRequest != null) return 'Waiting for your permission';
  if (state.isCompacting) return 'Making room in the chat…';
  if (state.isBusy) {
    final step = state.running?.messages
        ?.lastWhere((m) => m.isUser, orElse: () => Message(isUser: true))
        .step
        ?.split(':')
        .first;
    return step == null ? 'Answering…' : 'Answering… $step';
  }
  return state.reading == null ? null : 'Reading your file…';
}
