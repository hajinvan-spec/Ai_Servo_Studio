import 'dart:convert';
import 'dart:typed_data';

import '../sigma_csv.dart';

final _model = RegExp(
  r'^[A-Z0-9][A-Z0-9-]{0,31}(?:\*{3})?$',
  caseSensitive: false,
);
final _hexId = RegExp(r'^[0-9A-Fa-f]{3}$');
final _decimal = RegExp(r'^-?[0-9]+$');

SigmaCatalog parseParameterFile(({String name, Uint8List bytes}) file) {
  if (!file.name.toLowerCase().endsWith('.usrs')) {
    return parseSigmaCsv(file.bytes);
  }
  return parseSigmaUsrs(file.bytes);
}

/// File-Spec 2, single-axis SigmaWin+ backup. The fields we retain are ASCII.
/// The source writer uses Shift_JIS and unquoted comma-separated records;
/// ignore localized metadata rather than decoding it with a guessed charset.
SigmaCatalog parseSigmaUsrs(Uint8List bytes) {
  final bom =
      bytes.length >= 3 &&
      bytes[0] == 0xef &&
      bytes[1] == 0xbb &&
      bytes[2] == 0xbf;
  final lines = const LineSplitter()
      .convert(latin1.decode(bom ? Uint8List.sublistView(bytes, 3) : bytes))
      .where((line) => line.isNotEmpty);
  final metadata = <String, String>{};
  final parameters = <SigmaParameter>[];
  final seen = <String>{};
  const keys = {
    'File-Spec',
    'FileType',
    'AXIS-NUM',
    'SERVO-TYPE',
    'UserPrmCnt',
  };
  for (final line in lines) {
    final fields = line.split(',');
    final key = fields.first;
    if (keys.contains(key)) {
      if (fields.length != 2 || metadata.containsKey(key)) {
        throw FormatException('USRS 필드 $key가 중복되거나 형식이 다릅니다.');
      }
      metadata[key] = fields[1];
    } else if (key == 'UserPrm') {
      final parameter = _readParameter(fields);
      if (!seen.add(parameter.number)) {
        throw FormatException('USRS에서 ${parameter.number} 번호가 중복됩니다.');
      }
      parameters.add(parameter);
    } else if (key.startsWith('UserPrm-') || key.startsWith('UserPrmCnt-')) {
      throw const FormatException('다축 USRS는 아직 지원하지 않습니다.');
    }
  }

  if (metadata['File-Spec'] != '2' ||
      metadata['FileType'] != 'User Parameters Data File') {
    throw const FormatException('File-Spec 2 SigmaWin+ USRS 백업만 지원합니다.');
  }
  if (metadata['AXIS-NUM'] != '1') {
    throw const FormatException('USRS는 단일 축 백업만 지원합니다.');
  }
  final model = metadata['SERVO-TYPE'];
  if (model == null || !_model.hasMatch(model)) {
    throw const FormatException('USRS의 SERVOPACK 모델명이 유효하지 않습니다.');
  }
  if (parameters.isEmpty ||
      int.tryParse(metadata['UserPrmCnt'] ?? '') != parameters.length) {
    throw const FormatException('USRS에 선언된 파라미터 수와 실제 레코드 수가 다릅니다.');
  }
  return SigmaCatalog(
    axes: [SigmaAxis(model: model, name: 'Axis A')],
    parameters: parameters,
  );
}

SigmaParameter _readParameter(List<String> fields) {
  if (fields.length != 5 || !_hexId.hasMatch(fields[1])) {
    throw const FormatException('USRS의 UserPrm 레코드 형식이 다릅니다.');
  }
  final id = fields[1].toUpperCase();
  final raw = fields[2];
  final number = _decimal.hasMatch(raw) ? int.tryParse(raw) : null;
  final size = int.tryParse(fields[3]);
  final flag = int.tryParse(fields[4]);
  if (number == null || !{1, 2, 4}.contains(size) || !{0, 1}.contains(flag)) {
    throw FormatException('USRS Pn$id의 값, 크기 또는 BTO 플래그가 유효하지 않습니다.');
  }
  final bits = size! * 8;
  if (number < -(1 << (bits - 1)) || number >= (1 << bits)) {
    throw FormatException('USRS Pn$id 원본값이 선언한 크기를 벗어납니다.');
  }
  return SigmaParameter(
    number: 'Pn$id',
    name: '—',
    unit: '',
    marker: '',
    group: 'Pn${id[0]}xx',
    values: [
      SigmaValue.fromCell(raw, register: (sizeBytes: size, btoFlag: flag!)),
    ],
  );
}
