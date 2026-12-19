import 'dart:io';

import 'allowed_hosts.dart';

/// Makes every Dart HTTP client in the process, including ones created inside
/// packages, refuse hosts that the user has not added.
void installNetworkGuard() => HttpOverrides.global = _GuardedOverrides();

class _GuardedOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      // Proxies from the environment would be another unapproved host.
      ..findProxy = ((_) => 'DIRECT')
      ..connectionFactory = (uri, proxyHost, proxyPort) {
        if (!AllowedHosts.allows(uri)) {
          throw SocketException(
            'Blocked: ${uri.host} is not one of your servers',
          );
        }
        return uri.scheme == 'https'
            ? SecureSocket.startConnect(uri.host, uri.port, context: context)
            : Socket.startConnect(uri.host, uri.port);
      };
  }
}
