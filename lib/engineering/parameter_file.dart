import 'dart:convert';
import 'dart:typed_data';

import '../sigma_csv.dart';

final _model = RegExp(
  r'^[A-Z0-9][A-Z0-9-]{0,31}(?:\*{3})?$',
  caseSensitive: false,
);
final _hexId = RegExp(r'^[0-9A-Fa-f]{1,3}$');
final _decimal = RegExp(r'^[+-]?[0-9]+$');
final _unsigned = RegExp(r'^[0-9]+$');
final _axisKey = RegExp(r'^(UserPrmCnt|UserPrm)(?:-([1-9][0-9]*))?$');
const _fileType = 'User Parameters Data File';
const _axisCapacity = 16;

SigmaCatalog parseParameterFile(({String name, Uint8List bytes}) file) {
  final name = file.name.toLowerCase();
  if (name.endsWith('.usrs')) return parseSigmaUsrs(file.bytes);
  if (name.endsWith('.usr')) return _parseSigmaBackup(file.bytes, usr: true);
  return parseSigmaCsv(file.bytes);
}

SigmaCatalog parseSigmaUsrs(Uint8List bytes) =>
    _parseSigmaBackup(bytes, usr: false);

/// Reads the ASCII fields from unquoted records in a Shift_JIS container.
SigmaCatalog _parseSigmaBackup(Uint8List bytes, {required bool usr}) {
  final bom =
      bytes.length >= 3 &&
      bytes[0] == 0xef &&
      bytes[1] == 0xbb &&
      bytes[2] == 0xbf;
  final lines = const LineSplitter().convert(
    latin1.decode(bom ? Uint8List.sublistView(bytes, 3) : bytes),
  );
  final metadata = <String, String>{};
  final axisData = <int, Map<String, List<String>>>{};
  final counts = <int, int>{};
  const keys = {'File-Spec', 'FileType', 'AXIS-NUM', 'SERVO-TYPE'};
  for (final line in lines) {
    final fields = line.split(',');
    final key = fields.first;
    if (keys.contains(key)) {
      if (fields.length != 2 || metadata.containsKey(key)) {
        throw FormatException('백업 필드 $key가 중복되거나 형식이 다릅니다.');
      }
      metadata[key] = fields[1].trim();
      continue;
    }
    if (!key.startsWith('UserPrm')) continue;
    final match = _axisKey.firstMatch(key);
    final suffix = match?.group(2);
    final axis = suffix == null ? 1 : _parseUnsigned(suffix);
    if (match == null ||
        axis == null ||
        axis > _axisCapacity ||
        suffix == '1') {
      throw FormatException('백업의 축 키 $key가 유효하지 않습니다.');
    }
    if (match.group(1) == 'UserPrmCnt') {
      final count = fields.length == 2
          ? _parseUnsigned(fields[1].trim())
          : null;
      if (count == null || counts.containsKey(axis)) {
        throw FormatException('축 $axis의 파라미터 수가 중복되거나 유효하지 않습니다.');
      }
      counts[axis] = count;
    } else {
      final id = fields.length >= 3 ? fields[1].trim() : '';
      if (!_hexId.hasMatch(id)) {
        throw FormatException('축 $axis의 UserPrm 번호가 지원하는 16진 형식이 아닙니다.');
      }
      final number = 'Pn${id.toUpperCase().padLeft(3, '0')}';
      final records = axisData.putIfAbsent(axis, () => {});
      if (records.containsKey(number)) {
        throw FormatException('축 $axis에서 $number 번호가 중복됩니다.');
      }
      records[number] = fields;
    }
  }

  final spec = metadata['File-Spec'];
  final type = metadata['FileType'];
  final legacy = usr && (spec == null || spec == '1');
  if (!(spec == '2' && type == _fileType) &&
      !(legacy && (type == null || type == _fileType))) {
    throw const FormatException('지원하는 SigmaWin+ 파라미터 백업 헤더가 아닙니다.');
  }
  final axisText = metadata['AXIS-NUM'];
  final axisCount = axisText == null && usr
      ? 1
      : _parseUnsigned(axisText ?? '');
  if (axisCount == null ||
      axisCount == 0 ||
      axisCount > _axisCapacity ||
      counts.length != axisCount ||
      counts.keys.any((axis) => axis > axisCount) ||
      axisData.keys.any((axis) => axis > axisCount)) {
    throw const FormatException('백업에 선언된 축 수와 축 레코드가 일치하지 않습니다.');
  }
  final model = metadata['SERVO-TYPE'];
  if (model == null || !_model.hasMatch(model)) {
    throw const FormatException('백업의 SERVOPACK 모델명이 없거나 유효하지 않습니다.');
  }
  final valuesByParameter = <String, Map<int, SigmaValue>>{};
  for (var axis = 1; axis <= axisCount; axis++) {
    final records = axisData[axis] ?? const <String, List<String>>{};
    if (counts[axis] != records.length) {
      throw FormatException('축 $axis에 선언된 파라미터 수와 실제 레코드 수가 다릅니다.');
    }
    for (final entry in records.entries) {
      valuesByParameter.putIfAbsent(entry.key, () => {})[axis] = _readValue(
        '축 $axis ${entry.key}',
        entry.value,
        allowOptionalMetadata: legacy,
      );
    }
  }
  if (valuesByParameter.isEmpty) {
    throw const FormatException('백업에 파라미터가 없습니다.');
  }
  return SigmaCatalog(
    axes: [
      for (var axis = 1; axis <= axisCount; axis++)
        SigmaAxis(
          model: model,
          name: axis <= 26
              ? 'Axis ${String.fromCharCode(64 + axis)}'
              : 'Axis $axis',
        ),
    ],
    parameters: [
      for (final entry in valuesByParameter.entries)
        SigmaParameter(
          number: entry.key,
          name: '—',
          unit: '',
          marker: '',
          group: 'Pn${entry.key[2]}xx',
          values: [
            for (var axis = 1; axis <= axisCount; axis++)
              entry.value[axis] ?? SigmaValue.missing(),
          ],
        ),
    ],
  );
}

int? _parseUnsigned(String value) =>
    _unsigned.hasMatch(value) ? int.tryParse(value) : null;

SigmaValue _readValue(
  String label,
  List<String> fields, {
  required bool allowOptionalMetadata,
}) {
  if (fields.length > 5 || (fields.length != 5 && !allowOptionalMetadata)) {
    throw FormatException('$label 레코드의 필드 수가 유효하지 않습니다.');
  }
  final raw = fields[2];
  final token = raw.trim();
  final number = _decimal.hasMatch(token) ? int.tryParse(token) : null;
  final size = fields.length > 3 ? _parseUnsigned(fields[3].trim()) : null;
  final flag = fields.length > 4 ? _parseUnsigned(fields[4].trim()) : null;
  if (number == null ||
      (fields.length > 3 && !{1, 2, 4}.contains(size)) ||
      (fields.length > 4 && !{0, 1}.contains(flag))) {
    throw FormatException('$label의 값, 크기 또는 BTO 플래그가 유효하지 않습니다.');
  }
  final bits = (size ?? 4) * 8;
  if (number < -(1 << (bits - 1)) || number >= (1 << bits)) {
    throw FormatException('$label의 원본값이 저장 범위를 벗어납니다.');
  }
  return SigmaValue.fromCell(raw, register: (sizeBytes: size, btoFlag: flag));
}
