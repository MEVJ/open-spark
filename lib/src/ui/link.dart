import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// Shows where a link goes before opening it in the browser. The address can
/// come from a model or a web page, and opening it tells that site something.
Future<void> showLink(BuildContext context, String address) async {
  final url = Uri.tryParse(address.trim());
  final canOpen =
      url != null &&
      (url.isScheme('https') || url.isScheme('http')) &&
      url.host.isNotEmpty;
  final messenger = ScaffoldMessenger.of(context);
  final action = await showDialog<String>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(canOpen ? 'Open ${url.host}?' : 'Link'),
      content: SingleChildScrollView(child: SelectableText(address)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialog, 'copy'),
          child: const Text('Copy'),
        ),
        if (canOpen)
          FilledButton(
            onPressed: () => Navigator.pop(dialog, 'open'),
            child: const Text('Open'),
          ),
      ],
    ),
  );
  if (action == 'copy') {
    await Clipboard.setData(ClipboardData(text: address));
    messenger.showSnackBar(const SnackBar(content: Text('Link copied')));
  } else if (action == 'open') {
    var opened = false;
    try {
      opened = await launchUrl(url!, mode: LaunchMode.externalApplication);
    } on PlatformException {
      // Explained below.
    }
    if (!opened) {
      messenger.showSnackBar(
        const SnackBar(content: Text('No browser could open the link.')),
      );
    }
  }
}
