import 'dart:io';

/// Windows, macOS or Linux, where the menu stays open and picked files are the
/// user's originals.
final isDesktop = Platform.isWindows || Platform.isMacOS || Platform.isLinux;
