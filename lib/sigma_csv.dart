import 'dart:convert';
import 'dart:typed_data';

import 'package:csv/csv.dart';

const sigmaAssetPath = 'assets/SigmaX_Parameters.csv';

final _parameterNumber = RegExp(
  r'^(?:[0-9A-F]+-)?Pn([0-9A-F])[0-9A-F]{2}(?:\.[0-9]+(?:-[0-9]+)?)?$',
  caseSensitive: false,
);

class SigmaCatalog {
  SigmaCatalog({
    required List<SigmaAxis> axes,
    required List<SigmaParameter> parameters,
  }) : axes = List.unmodifiable(axes),
       parameters = List.unmodifiable(parameters);

  final List<SigmaAxis> axes;
  final List<SigmaParameter> parameters;
}

class SigmaAxis {
  const SigmaAxis({required this.model, required this.name});

  final String model;
  final String name;
}

class SigmaParameter {
  SigmaParameter({
    required this.number,
    required this.name,
    required this.unit,
    required this.marker,
    required this.group,
    required List<SigmaValue> values,
  }) : values = List.unmodifiable(values);

  final String number;
  final String name;
  final String unit;
  final String marker;
  final String group;
  final List<SigmaValue> values;

  SigmaParameter withValues(List<SigmaValue> values) => SigmaParameter(
    number: number,
    name: name,
    unit: unit,
    marker: marker,
    group: group,
    values: values,
  );

  late final String searchText = [number, name, unit].join(' ').toLowerCase();
}

typedef BackupRegister = ({int? sizeBytes, int? btoFlag});

class SigmaValue {
  SigmaValue.fromCell(this.csvText, {this.register})
    : _separator = csvText.indexOf('：'),
      isMissing = false;

  SigmaValue.missing()
    : csvText = '',
      register = null,
      _separator = -1,
      isMissing = true;

  final String csvText;
  final BackupRegister? register;
  final bool isMissing;
  final int _separator;

  late final String searchText = csvText.toLowerCase();

  bool get hasDescription => _separator >= 0;
  String get raw => hasDescription ? csvText.substring(0, _separator) : csvText;
  String get display =>
      hasDescription ? csvText.substring(_separator + 1) : csvText;
}

SigmaCatalog parseSigmaCsv(Uint8List bytes) {
  final String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException {
    throw const FormatException('UTF-8 CSV 파일을 선택하세요.');
  }

  // Keep fields as strings, including padded decimal and hexadecimal values.
  final rows = Csv(
    autoDetect: false,
    dynamicTyping: false,
    skipEmptyLines: false,
  ).decode(text);
  final headerIndex = rows.indexWhere((row) => !_isBlank(row));
  if (headerIndex < 0 ||
      headerIndex + 1 >= rows.length ||
      !_hasParameterHeaders(rows[headerIndex]) ||
      !_hasParameterHeaders(rows[headerIndex + 1])) {
    throw const FormatException(
      '모델명과 축 이름이 포함된 SigmaWin+ CSV 헤더 두 줄을 찾을 수 없습니다.',
    );
  }

  final modelHeader = rows[headerIndex];
  final axisHeader = rows[headerIndex + 1];
  if (modelHeader.length != axisHeader.length) {
    throw const FormatException('모델과 축 헤더의 열 수가 다릅니다.');
  }

  final axes = <SigmaAxis>[];
  var model = '';
  for (var column = 4; column < modelHeader.length; column++) {
    final modelCell = (modelHeader[column] as String).trim();
    if (modelCell.isNotEmpty) model = modelCell;
    final axis = (axisHeader[column] as String).trim();
    if (model.isEmpty || axis.isEmpty) {
      throw FormatException('${column + 1}번째 열에 모델명 또는 축 이름이 없습니다.');
    }
    axes.add(SigmaAxis(model: model, name: axis));
  }

  final parameters = <SigmaParameter>[];
  for (var index = headerIndex + 2; index < rows.length; index++) {
    final row = rows[index].cast<String>();
    if (_isBlank(row)) continue;
    final record = index + 1;
    if (row.length != modelHeader.length) {
      throw FormatException(
        'CSV 레코드 $record의 열 수가 다릅니다 '
        '(예상 ${modelHeader.length}, 실제 ${row.length}).',
      );
    }
    final number = row[1].trim();
    final match = _parameterNumber.firstMatch(number);
    if (match == null || row[2].trim().isEmpty) {
      throw FormatException('CSV 레코드 $record의 파라미터 번호 또는 이름을 확인하세요.');
    }
    parameters.add(
      SigmaParameter(
        number: number,
        name: row[2],
        unit: row[3],
        marker: row[0],
        group: 'Pn${match.group(1)!.toUpperCase()}xx',
        values: row.skip(4).map(SigmaValue.fromCell).toList(),
      ),
    );
  }
  if (parameters.isEmpty) {
    throw const FormatException('CSV에 파라미터가 없습니다.');
  }
  return SigmaCatalog(axes: axes, parameters: parameters);
}

bool _hasParameterHeaders(List<dynamic> row) =>
    row.length >= 5 &&
    (row[0] as String).trim().isEmpty &&
    (row[1] as String).trim().toLowerCase() == 'no.' &&
    (row[2] as String).trim().toLowerCase() == 'name' &&
    (row[3] as String).trim().toLowerCase() == 'unit';

bool _isBlank(List<dynamic> row) =>
    row.length == 1 && (row.single as String).trim().isEmpty;
