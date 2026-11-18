import 'dart:convert';

import 'package:flutter/services.dart';

import '../engineering/parameter_project.dart';
import '../sigma_csv.dart';

const sigmaUsbParameterModel = 'SGD7S-R90A20A';
const usbFeedbackSpeed = 'Feedback speed (raw)';
const usbReferenceSpeed = 'Reference speed (raw)';
const sigmaUsbWritable = <String, (int min, int max)>{
  'Pn100': (10, 20000),
  'Pn101': (15, 51200),
  'Pn102': (10, 20000),
  'Pn103': (0, 20000),
};

Future<ParameterSnapshot> parseSigmaUsbParameters(
  Object? response,
  int station,
) async {
  final catalog = jsonDecode(
    await rootBundle.loadString('assets/sigma7_parameter_catalog.json'),
  ) as List;
  final parameters = <int, Map<String, dynamic>>{
    for (final definition in catalog.cast<Map<String, dynamic>>())
      definition['number'] as int: definition,
  };
  if (response
      case {
        'model': sigmaUsbParameterModel,
        'parameters': final List<Object?> records,
      }
      when records.length == parameters.length) {
    final rows = <SigmaParameter>[];
    final seen = <int>{};
    for (final record in records) {
      if (record case [int number, final raw, int size]
          when parameters[number]?['size'] == size &&
              (raw == null ||
                  (raw is int && raw >= 0 && raw < (1 << (8 * size)))) &&
              seen.add(number)) {
        final definition = parameters[number]!;
        final id = number.toRadixString(16).toUpperCase().padLeft(3, '0');
        rows.add(
          SigmaParameter(
            number: 'Pn$id',
            name: definition['name'] as String,
            unit: definition['unit'] as String,
            marker: '',
            group: 'Pn${id[0]}xx',
            values: [
              if (raw is int)
                _usbValue(
                  raw,
                  size,
                  definition['digits'] as int,
                  definition['hex'] as bool,
                  definition['signed'] as bool,
                )
              else
                SigmaValue.missing(),
            ],
          ),
        );
      } else {
        throw const FormatException('USB 파라미터 응답의 번호, 값 또는 크기가 올바르지 않습니다.');
      }
    }
    return ParameterSnapshot(
      'USB · $sigmaUsbParameterModel · 국번 $station',
      SigmaCatalog(
        axes: [SigmaAxis(model: sigmaUsbParameterModel, name: 'USB $station')],
        parameters: rows,
      ),
    );
  }
  throw const FormatException('이 장비의 USB 파라미터 응답을 확인할 수 없습니다.');
}

SigmaValue _usbValue(
  int raw,
  int size,
  int digits,
  bool hexadecimal,
  bool signed,
) {
  final value = signed ? raw.toSigned(size * 8) : raw;
  final padded = value.abs().toString().padLeft(digits + 1, '0');
  final split = padded.length - digits;
  final magnitude = digits == 0
      ? padded
      : '${padded.substring(0, split)}.${padded.substring(split)}';
  final display = hexadecimal
      ? '0x${raw.toRadixString(16).toUpperCase().padLeft(size * 2, '0')}'
      : '${value < 0 ? '-' : ''}$magnitude';
  return SigmaValue.fromCell(
    '$value：$display',
    register: (sizeBytes: size, btoFlag: null),
  );
}
