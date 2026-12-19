/// The only places this app may connect to: servers the user has added.
class AllowedHosts {
  AllowedHosts._();

  static final Set<String> _saved = {};
  static final Set<String> _testing = {};

  static String _key(Uri uri) => '${uri.host.toLowerCase()}:${uri.port}';

  static void replaceAll(Iterable<Uri> servers) {
    _saved
      ..clear()
      ..addAll(servers.map(_key));
  }

  /// Allows [server] while [action] tests a connection not yet saved.
  static Future<T> whileTesting<T>(
    Uri server,
    Future<T> Function() action,
  ) async {
    _testing.add(_key(server));
    try {
      return await action();
    } finally {
      _testing.remove(_key(server));
    }
  }

  static bool allows(Uri uri) {
    final key = _key(uri);
    return _saved.contains(key) || _testing.contains(key);
  }
}
