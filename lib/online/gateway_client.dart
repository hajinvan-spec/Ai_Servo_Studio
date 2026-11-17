import 'dart:convert';
import 'dart:io';

class GatewayException implements Exception {
  const GatewayException(this.message);
  final String message;
}

class GatewaySignal {
  const GatewaySignal(this.key, this.label, this.unit, this.value, this.words);

  final String key;
  final String label;
  final String unit;
  final num value;
  final List<int> words;
}

class GatewaySnapshot {
  const GatewaySnapshot(this.controller, this.sampledAt, this.signals);

  final String controller;
  final DateTime sampledAt;
  final List<GatewaySignal> signals;

  factory GatewaySnapshot.fromJson(Object? json) {
    if (json
        case {
          'schema': 1,
          'source': 'controller_modbus_tcp',
          'controller': final String controller,
          'sampled_at': final String time,
          'signals': final List<dynamic> signals,
        }
        when controller.trim().isNotEmpty &&
            controller.length <= 100 &&
            signals.isNotEmpty &&
            signals.length <= 64) {
      final timestamp = DateTime.tryParse(time);
      if (timestamp == null || !timestamp.isUtc) throw _invalidResponse;
      final keys = <String>{};
      final readings = <GatewaySignal>[];
      for (final signal in signals) {
        if (signal
            case {
              'key': final String key,
              'label': final String label,
              'unit': final String unit,
              'value': final num value,
              'words': final List<dynamic> words,
            }
            when key.isNotEmpty &&
                label.isNotEmpty &&
                value.isFinite &&
                words.isNotEmpty &&
                words.length <= 2 &&
                words.every(
                  (word) => word is int && word >= 0 && word <= 65535,
                ) &&
                keys.add(key)) {
          readings.add(
            GatewaySignal(
              key,
              label,
              unit,
              value,
              List<int>.unmodifiable(words.cast<int>()),
            ),
          );
        } else {
          throw _invalidResponse;
        }
      }
      return GatewaySnapshot(
        controller,
        timestamp,
        List.unmodifiable(readings),
      );
    }
    throw _invalidResponse;
  }
}

const _invalidResponse = GatewayException('게이트웨이 응답 형식이 올바르지 않습니다.');
final _tokenFormat = RegExp(r'^[A-Za-z0-9_-]{32,128}$');

class GatewayClient {
  GatewayClient(String origin, String token)
    : _endpoint = _parseOrigin(origin),
      _token = _parseToken(token);

  final Uri _endpoint;
  final String _token;

  static Uri _parseOrigin(String input) {
    final uri = Uri.tryParse(input.trim());
    final local = uri?.host == '127.0.0.1';
    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        (uri.scheme != 'https' && !(uri.scheme == 'http' && local)) ||
        uri.userInfo.isNotEmpty ||
        !{'', '/'}.contains(uri.path) ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw const GatewayException(
        'HTTPS 게이트웨이 주소를 입력하세요. 로컬 테스트에는 http://127.0.0.1만 허용됩니다.',
      );
    }
    return uri.replace(path: '/v1/snapshot');
  }

  static String _parseToken(String input) {
    final token = input.trim();
    if (!_tokenFormat.hasMatch(token)) {
      throw const GatewayException('게이트웨이 토큰을 확인하세요.');
    }
    return token;
  }

  Future<GatewaySnapshot> poll() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      return await _request(client).timeout(
        const Duration(seconds: 6),
        onTimeout: () => throw const GatewayException('게이트웨이 응답 시간이 초과되었습니다.'),
      );
    } on HandshakeException {
      throw const GatewayException('게이트웨이의 TLS 인증서를 검증할 수 없습니다.');
    } on IOException {
      throw const GatewayException('게이트웨이에 연결할 수 없습니다.');
    } on FormatException {
      throw _invalidResponse;
    } finally {
      client.close(force: true);
    }
  }

  Future<GatewaySnapshot> _request(HttpClient client) async {
    final request = await client.getUrl(_endpoint);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $_token');
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    final response = await request.close();
    switch (response.statusCode) {
      case HttpStatus.ok:
        break;
      case HttpStatus.unauthorized:
        throw const GatewayException('게이트웨이 토큰이 일치하지 않습니다.');
      case HttpStatus.badGateway:
        throw const GatewayException(
          '게이트웨이가 컨트롤러 읽기에 실패했습니다. 컨트롤러 설정과 연결을 확인하세요.',
        );
      default:
        throw const GatewayException('게이트웨이가 읽기 요청을 완료하지 못했습니다.');
    }
    final bytes = <int>[];
    await for (final chunk in response) {
      if (bytes.length + chunk.length > 65536) throw _invalidResponse;
      bytes.addAll(chunk);
    }
    return GatewaySnapshot.fromJson(jsonDecode(utf8.decode(bytes)));
  }
}
