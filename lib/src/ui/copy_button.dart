import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Copies [text] and shows a tick for a moment.
class CopyButton extends StatefulWidget {
  const CopyButton(this.text, {super.key, this.tooltip = 'Copy', this.label});

  final String text;
  final String tooltip;
  final String? label;

  @override
  State<CopyButton> createState() => _CopyButtonState();
}

class _CopyButtonState extends State<CopyButton> {
  Timer? _reset;
  bool _copied = false;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.text));
    if (!mounted) return;
    setState(() => _copied = true);
    _reset?.cancel();
    _reset = Timer(const Duration(seconds: 2), () {
      setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    final icon = Icon(
      _copied ? Icons.check_rounded : Icons.copy_rounded,
      size: 18,
      color: color,
    );
    final label = widget.label;
    if (label == null) {
      return IconButton(tooltip: widget.tooltip, icon: icon, onPressed: _copy);
    }
    return TextButton.icon(
      onPressed: _copy,
      icon: icon,
      label: Text(_copied ? 'Copied' : label, style: TextStyle(color: color)),
    );
  }
}
