import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:spark_chat/src/net/allowed_hosts.dart';
import 'package:spark_chat/src/net/network_guard_io.dart';
import 'package:test/test.dart';

void main() {
  test('only servers the user added can be reached', () async {
    var hits = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) {
      hits++;
      r.response.close();
    });
    final uri = Uri.parse('http://127.0.0.1:${server.port}/');

    installNetworkGuard();
    addTearDown(() async {
      HttpOverrides.global = null;
      await server.close(force: true);
    });

    AllowedHosts.replaceAll([]);
    await expectLater(http.get(uri), throwsA(isA<Exception>()));
    expect(hits, 0);

    AllowedHosts.replaceAll([uri]);
    expect((await http.get(uri)).statusCode, 200);

    AllowedHosts.replaceAll([]);
    await AllowedHosts.whileTesting(uri, () => http.get(uri));
    expect(hits, 2);
    await expectLater(http.get(uri), throwsA(isA<Exception>()));
    expect(hits, 2);
  });
}
