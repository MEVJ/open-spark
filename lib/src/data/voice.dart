import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'speakable.dart';

/// Dictation and reading aloud, with what the device itself offers. Nothing is
/// sent anywhere: without offline support the buttons stay hidden.
class Voice extends ChangeNotifier {
  static const _channel = MethodChannel('open_spark/voice');

  bool canListen = false;
  bool canSpeak = false;
  bool isListening = false;

  /// The reply that is being read aloud.
  Object? speaking;

  void Function(String text)? _onHeard;
  void Function(String error)? _onError;

  Future<void> load() async {
    if (!Platform.isAndroid && !Platform.isIOS && !Platform.isMacOS) return;
    _channel.setMethodCallHandler(_handle);
    final can = await _channel.invokeMapMethod<String, bool>('abilities');
    canListen = can?['listen'] ?? false;
    canSpeak = can?['speak'] ?? false;
    notifyListeners();
  }

  Future<void> _handle(MethodCall call) async {
    final value = call.arguments as String?;
    switch (call.method) {
      case 'heard' when isListening:
        _onHeard?.call(value!);
      case 'ended' when isListening:
        isListening = false;
        notifyListeners();
        if (value != null) _onError?.call(value);
      case 'spoken' when speaking != null:
        speaking = null;
        notifyListeners();
        if (value != null) _onError?.call(value);
    }
  }

  /// [onHeard] gets everything since the start each time. [onError] gets
  /// 'denied', 'language' or 'failed'.
  Future<void> listen({
    required void Function(String text) onHeard,
    required void Function(String error) onError,
  }) async {
    await stopSpeaking();
    _onHeard = onHeard;
    _onError = onError;
    isListening = true;
    notifyListeners();
    await _channel.invokeMethod<void>('listen');
  }

  /// Ends after the last words have been recognised.
  Future<void> finishListening() =>
      _channel.invokeMethod<void>('stopListening');

  /// Ends at once and ignores what is still to come.
  Future<void> cancelListening() async {
    if (!isListening) return;
    isListening = false;
    notifyListeners();
    await _channel.invokeMethod<void>('cancelListening');
  }

  Future<void> downloadLanguage() =>
      _channel.invokeMethod<void>('downloadLanguage');

  /// [reply] is what [speaking] is set to meanwhile. [onError] gets 'voice' or
  /// 'failed'.
  Future<void> speak(
    Object reply,
    String markdown, {
    required void Function(String error) onError,
  }) async {
    await cancelListening();
    final parts = speakable(markdown);
    if (parts.isEmpty) return;
    _onError = onError;
    speaking = reply;
    notifyListeners();
    await _channel.invokeMethod<void>('speak', parts);
  }

  Future<void> stopSpeaking() async {
    if (speaking == null) return;
    speaking = null;
    notifyListeners();
    await _channel.invokeMethod<void>('stopSpeaking');
  }
}

final voice = Voice();
