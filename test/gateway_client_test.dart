import 'dart:convert';
import 'dart:io';

import 'package:ai_servo_studio/online/gateway_client.dart';
import 'package:flutter_test/flutter_test.dart';

const _token = 'local_test_token_for_gateway_1234';
const _sample = {
  'schema': 1,
  'source': 'controller_modbus_tcp',
  'controller': 'Test Controller',
  'sampled_at': '2026-11-17T01:00:00+00:00',
  'signals': [
    {
      'key': 'speed',
      'label': 'Fixture speed',
      'unit': 'rpm',
      'value': -1.2,
      'words': [65524],
    },
  ],
};

void main() {
  test(
    'fetches an authenticated live snapshot and reports upstream failures',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var fail = false;
      server.listen((request) {
        expect(request.method, 'GET');
        expect(request.uri.path, '/v1/snapshot');
        expect(
          request.headers.value(HttpHeaders.authorizationHeader),
          'Bearer $_token',
        );
        request.response.statusCode = fail ? 502 : 200;
        request.response.write(jsonEncode(_sample));
        request.response.close();
      });
      final client = GatewayClient('http://127.0.0.1:${server.port}', _token);
      final sample = await client.poll();
      expect(sample.controller, 'Test Controller');
      expect(sample.sampledAt.isUtc, isTrue);
      expect(sample.signals.single.value, -1.2);
      expect(sample.signals.single.words, [65524]);

      fail = true;
      await expectLater(client.poll(), throwsA(isA<GatewayException>()));
    },
  );

  test('rejects plaintext remote destinations and untyped samples', () {
    for (final address in [
      'http://192.0.2.1:8765',
      'https://example.com/custom',
      'https://user@example.com',
    ]) {
      expect(
        () => GatewayClient(address, _token),
        throwsA(isA<GatewayException>()),
      );
    }
    expect(
      () => GatewaySnapshot.fromJson({..._sample, 'source': 'simulation'}),
      throwsA(isA<GatewayException>()),
    );
    expect(
      () => GatewaySnapshot.fromJson({
        ..._sample,
        'sampled_at': '2026-11-17T01:00:00',
      }),
      throwsA(isA<GatewayException>()),
    );
  });
}
