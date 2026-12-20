import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';

/// Reaches what only Android offers.
const appChannel = MethodChannel('open_spark/app');

/// What another app shared with this one.
class SharedContent {
  const SharedContent(this.text, this.files, this.failed);

  final String text;
  final List<(XFile, bool isPhoto)> files;
  final int failed;
}

void listenForShared(void Function()? onShared) {
  if (!Platform.isAndroid) return;
  appChannel.setMethodCallHandler(
    onShared == null
        ? null
        : (call) async {
            if (call.method == 'shared') onShared();
          },
  );
}

/// Each share is returned once.
Future<SharedContent?> takeShared() async {
  if (!Platform.isAndroid) return null;
  final found = await appChannel.invokeMapMethod<String, Object?>('takeShared');
  if (found == null) return null;
  return SharedContent((found['text'] as String? ?? '').trim(), [
    for (final file in (found['files']! as List).cast<Map>())
      (XFile(file['path'] as String), file['isPhoto'] as bool),
  ], found['failed']! as int);
}
