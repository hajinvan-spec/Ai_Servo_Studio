import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../online/gateway_client.dart';
import 'sigmawin_shell.dart';

const _localGatewayAddress = 'http://127.0.0.1:8765';
const _usbChannel = MethodChannel('ai_servo_studio/usb');

class GatewayWorkspace extends StatefulWidget {
  const GatewayWorkspace({super.key, required this.onConnectionChanged});

  final ValueChanged<String?> onConnectionChanged;

  @override
  State<GatewayWorkspace> createState() => GatewayWorkspaceState();
}

class GatewayWorkspaceState extends State<GatewayWorkspace> {
  final _origin = TextEditingController();
  final _token = TextEditingController();
  final _station = TextEditingController(text: '1');
  GatewayClient? _client;
  GatewaySnapshot? _snapshot;
  Timer? _timer;
  String? _error;
  String? _usbStatus;
  int? _usbStation;
  bool get _hasSession => _usbStation != null || _client != null;
  bool _checkingUsb = false;
  bool _reading = false;
  bool _online = false;
  int _generation = 0;

  @override
  void dispose() {
    _timer?.cancel();
    _generation++;
    _origin.dispose();
    _token.dispose();
    _station.dispose();
    super.dispose();
  }

  void disconnect() {
    _timer?.cancel();
    _generation++;
    final wasOnline = _online;
    setState(() {
      _online = false;
      _reading = false;
      _client = null;
      _usbStation = null;
      _snapshot = null;
      _error = null;
    });
    if (wasOnline) widget.onConnectionChanged(null);
  }

  void _connect() {
    if (_hasSession || _reading) return;
    try {
      final client = GatewayClient(_origin.text, _token.text);
      _client = client;
      _snapshot = null;
      _poll(++_generation);
    } on GatewayException catch (error) {
      setState(() => _error = error.message);
    }
  }

  Future<void> _checkUsb() async {
    setState(() => _checkingUsb = true);
    var status = 'macOS USB 목록을 확인할 수 없습니다.';
    try {
      final found = await _usbChannel.invokeMethod<bool>('hasSigmaUsb');
      if (found == true) {
        status = 'USB 인식됨 · YASKAWA SIGMA SERIES';
      } else if (found == false) {
        status = 'macOS USB 목록에 YASKAWA SIGMA SERIES가 없습니다.';
      }
    } on PlatformException {
      // Show the registry error status.
    } on MissingPluginException {
      // Show the same status if the native method is unavailable.
    }
    if (!mounted) return;
    setState(() {
      _usbStatus = status;
      _checkingUsb = false;
    });
  }

  void _connectUsb() {
    if (_hasSession || _checkingUsb || _reading) return;
    final station = int.tryParse(_station.text.trim());
    if (station == null || station < 1 || station > 239) {
      setState(() => _error = '국번은 1~239 사이의 숫자를 입력하세요.');
      return;
    }
    _usbStation = station;
    _snapshot = null;
    _poll(++_generation);
  }

  Future<GatewaySnapshot> _readUsbSnapshot(int station) async {
    try {
      final response = await _usbChannel.invokeMethod<Object>(
        'readSigmaUsbSnapshot',
        station,
      );
      if (response
          case {
            'model': final String model,
            'words': [int speed, int alarm, int status],
          }
          when model.isNotEmpty &&
              [
                speed,
                alarm,
                status,
              ].every((word) => word >= 0 && word <= 0xFFFF)) {
        return GatewaySnapshot(model, DateTime.now(), [
          GatewaySignal('speed', '피드백 속도 (원본)', '', speed.toSigned(16), [
            speed,
          ]),
          GatewaySignal('alarm', '알람 코드', '', alarm, [alarm]),
          GatewaySignal('status', '드라이브 상태 (원본)', '', status, [status]),
        ]);
      }
      throw const GatewayException('서보의 응답 형식을 확인할 수 없습니다.');
    } on PlatformException catch (error) {
      throw GatewayException(switch (error.code) {
        'not_found' => 'YASKAWA USB 장치가 없습니다.',
        'multiple' => 'YASKAWA USB 장치가 여러 대입니다. 조회할 장치 한 대를 연결하세요.',
        'no_response' => '국번 $station에서 응답이 없습니다. Android 앱의 국번을 확인하세요.',
        'invalid_response' => '서보의 응답 형식을 확인할 수 없습니다.',
        _ => 'USB 인터페이스를 열거나 읽을 수 없습니다.',
      });
    } on MissingPluginException {
      throw const GatewayException('이 앱 빌드에는 USB 온라인 기능이 없습니다.');
    }
  }

  Future<void> _poll(int generation) async {
    final client = _client;
    final station = _usbStation;
    if ((client == null && station == null) || _reading) return;
    setState(() {
      _error = null;
      _reading = true;
    });
    try {
      final sample = station == null
          ? await client!.poll()
          : await _readUsbSnapshot(station);
      if (!mounted || generation != _generation) return;
      final wasOnline = _online;
      final previousModel = _snapshot?.controller;
      setState(() {
        _snapshot = sample;
        _online = true;
        _reading = false;
      });
      if (!wasOnline && station == null) _token.clear();
      if (!wasOnline || previousModel != sample.controller) {
        widget.onConnectionChanged(sample.controller);
      }
      _timer = Timer(const Duration(seconds: 1), () => _poll(generation));
    } on GatewayException catch (error) {
      if (!mounted || generation != _generation) return;
      final wasOnline = _online;
      setState(() {
        _error = error.message;
        _online = false;
        _reading = false;
        if (_snapshot == null) _client = null;
      });
      if (wasOnline) widget.onConnectionChanged(null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sample = _snapshot;
    final usbActive = _usbStation != null;
    final locked = _hasSession;
    return Material(
      color: Colors.white,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          if (defaultTargetPlatform == TargetPlatform.macOS) ...[
            const Text(
              'SERVOPACK USB (CN7)',
              style: TextStyle(fontSize: 20, color: headerBlue),
            ),
            const Text('USB로 서보의 속도, 알람, 상태값을 읽습니다.'),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 108,
                  child: TextField(
                    controller: _station,
                    enabled: !locked && !_checkingUsb,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'USB 국번'),
                    onSubmitted: (_) => _connectUsb(),
                  ),
                ),
                WinButton(
                  'USB 연결',
                  icon: Icons.usb,
                  onPressed: locked || _checkingUsb ? null : _connectUsb,
                ),
                if (usbActive) ...[
                  WinButton('USB 연결 해제', onPressed: disconnect),
                  if (!_online && !_reading)
                    WinButton('USB 다시 시도', onPressed: () => _poll(_generation)),
                  Text(
                    _online
                        ? 'USB ONLINE'
                        : _reading
                        ? 'USB 읽는 중…'
                        : 'USB OFFLINE',
                    style: TextStyle(
                      color: _online ? const Color(0xFF246B36) : Colors.black54,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ] else
                  TextButton(
                    onPressed: _checkingUsb ? null : _checkUsb,
                    child: const Text('USB 인식 확인'),
                  ),
              ],
            ),
            if (_usbStatus case final status?) Text(status),
            if (!usbActive) const Divider(height: 24),
          ],
          if (!usbActive) ...[
            const Text(
              'Connect through Device Gateway',
              style: TextStyle(fontSize: 20, color: headerBlue),
            ),
            const SizedBox(height: 8),
            const Text(
              'Gateway address는 게이트웨이를 실행한 컴퓨터의 HTTP(S) 주소입니다. '
              'Gateway token은 그 게이트웨이에서 발급합니다.',
            ),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('주소와 토큰 찾기'),
              children: [
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '앱과 같은 컴퓨터에서 실행 중이면 기본 주소를 사용합니다. '
                    '다른 컴퓨터에서 실행 중이면 운영자가 설정한 HTTPS 주소를 입력합니다. '
                    '토큰은 실행 터미널의 Gateway token 또는 운영자가 전달한 값을 사용합니다.',
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: locked
                        ? null
                        : () => setState(() {
                            _origin.text = _localGatewayAddress;
                            _error = null;
                          }),
                    child: const Text('같은 컴퓨터의 기본 주소 입력'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _origin,
              enabled: !locked,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Gateway address',
                hintText: 'https://gateway.example:8765',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _token,
              enabled: !locked,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(labelText: 'Gateway token'),
              onSubmitted: (_) => _connect(),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                WinButton(
                  'Connect',
                  icon: Icons.link,
                  onPressed: locked ? null : _connect,
                ),
                WinButton(
                  'Disconnect',
                  icon: Icons.link_off,
                  onPressed: locked ? disconnect : null,
                ),
                if (locked && !_online && !_reading)
                  WinButton(
                    'Retry',
                    icon: Icons.refresh,
                    onPressed: () => _poll(_generation),
                  ),
                Text(
                  _online
                      ? 'CONTROLLER ONLINE'
                      : _reading
                      ? 'READING…'
                      : 'OFFLINE',
                  style: TextStyle(
                    color: _online ? const Color(0xFF246B36) : Colors.black54,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ],
          if (_error case final message?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                message,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (sample != null) ...[
            const Divider(height: 24),
            Text(
              usbActive
                  ? '${sample.controller} · 국번 $_usbStation'
                  : sample.controller,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            Text(
              '${_online ? 'Sampled' : 'Last successful sample'} · ${sample.sampledAt.toLocal()}',
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columns: const [
                  DataColumn(label: Text('Signal')),
                  DataColumn(label: Text('Value'), numeric: true),
                  DataColumn(label: Text('Unit')),
                  DataColumn(label: Text('Register words')),
                ],
                rows: [
                  for (final signal in sample.signals)
                    DataRow(
                      cells: [
                        DataCell(Text(signal.label)),
                        DataCell(
                          Text(
                            usbActive && signal.key == 'alarm'
                                ? signal.value == 0
                                      ? '없음'
                                      : 'A.${signal.value.toInt().toRadixString(16).toUpperCase().padLeft(3, '0')}'
                                : signal.value.toStringAsPrecision(7),
                          ),
                        ),
                        DataCell(Text(signal.unit)),
                        DataCell(
                          Text(
                            signal.words
                                .map(
                                  (word) =>
                                      '0x${word.toRadixString(16).padLeft(4, '0').toUpperCase()}',
                                )
                                .join(' '),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
