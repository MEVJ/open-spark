import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../data/export.dart';
import '../data/models.dart';
import '../platform.dart';
import 'app.dart';

/// Hands the chat to another app, or saves it where the user wants.
Future<void> shareChat(BuildContext context, Chat chat) async {
  final messenger = ScaffoldMessenger.of(context);
  // iPads show the menu next to the place that was tapped.
  final box = context.findRenderObject() as RenderBox?;
  final origin = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
  final text = await AppScope.of(context, listen: false).exportChat(chat);
  final name = fileNameFor(chat.title);
  final file = XFile.fromData(
    Uint8List.fromList(utf8.encode(text)),
    mimeType: 'text/markdown',
    name: name,
  );
  try {
    if (!isDesktop) {
      await SharePlus.instance.share(
        ShareParams(
          files: [file],
          fileNameOverrides: [name],
          sharePositionOrigin: origin,
        ),
      );
      return;
    }
    final place = await getSaveLocation(suggestedName: name);
    if (place == null) return;
    await file.saveTo(place.path);
    messenger.showSnackBar(const SnackBar(content: Text('Chat saved')));
  } on Exception {
    messenger.showSnackBar(
      const SnackBar(content: Text("The chat couldn't be shared.")),
    );
  }
}
