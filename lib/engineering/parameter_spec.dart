import '../sigma_csv.dart';

const parameterSpecSource = 'SIEP C710812 01I · §14.2, §14.3';
final _decimal = RegExp(r'^[0-9]+$');
final _verifiedModel = RegExp(
  r'^(?:[0-9]+-)?SGDXS-R70A40A(?:\*{3})?$',
  caseSensitive: false,
);

class ParameterSpec {
  const ParameterSpec({
    required this.minRaw,
    required this.maxRaw,
    required this.defaultRaw,
    required this.csvUnit,
    required this.physicalUnit,
    required this.decimalPlaces,
  });

  final int minRaw;
  final int maxRaw;
  final int defaultRaw;
  final String csvUnit;
  final String physicalUnit;
  final int decimalPlaces;

  int? readRaw(String text) {
    final raw = text.trim();
    return _decimal.hasMatch(raw) ? int.tryParse(raw) : null;
  }

  String? validationError(String text) {
    final raw = readRaw(text);
    if (raw == null) return '10진 정수 원본값을 입력하세요.';
    if (raw < minRaw || raw > maxRaw) {
      return '원본값은 $minRaw~$maxRaw 범위여야 합니다.';
    }
    return null;
  }

  String toPhysical(int raw) {
    if (decimalPlaces == 0) return '$raw $physicalUnit';
    final digits = raw.toString().padLeft(decimalPlaces + 1, '0');
    final cut = digits.length - decimalPlaces;
    return '${digits.substring(0, cut)}.${digits.substring(cut)} $physicalUnit';
  }
}

// MECHATROLINK-4 pp. 675–676 and MECHATROLINK-III p. 762.
const _speedGain = ParameterSpec(
  minRaw: 10,
  maxRaw: 20000,
  defaultRaw: 400,
  csvUnit: '0.1Hz',
  physicalUnit: 'Hz',
  decimalPlaces: 1,
);
const _integral = ParameterSpec(
  minRaw: 15,
  maxRaw: 51200,
  defaultRaw: 2000,
  csvUnit: '0.01ms',
  physicalUnit: 'ms',
  decimalPlaces: 2,
);
const _positionGain = ParameterSpec(
  minRaw: 10,
  maxRaw: 20000,
  defaultRaw: 400,
  csvUnit: '0.1/s',
  physicalUnit: 's⁻¹',
  decimalPlaces: 1,
);
const _specs = {
  'PN100': _speedGain,
  'PN101': _integral,
  'PN102': _positionGain,
  'PN103': ParameterSpec(
    minRaw: 0,
    maxRaw: 65535,
    defaultRaw: 100,
    csvUnit: '%',
    physicalUnit: '%',
    decimalPlaces: 0,
  ),
  'PN104': _speedGain,
  'PN105': _integral,
  'PN106': _positionGain,
  'PN109': ParameterSpec(
    minRaw: 0,
    maxRaw: 100,
    defaultRaw: 0,
    csvUnit: '%',
    physicalUnit: '%',
    decimalPlaces: 0,
  ),
  'PN10A': ParameterSpec(
    minRaw: 0,
    maxRaw: 6400,
    defaultRaw: 0,
    csvUnit: '0.01ms',
    physicalUnit: 'ms',
    decimalPlaces: 2,
  ),
};

ParameterSpec? findParameterSpec(SigmaAxis axis, SigmaParameter parameter) {
  if (!_verifiedModel.hasMatch(axis.model.trim())) return null;
  final spec = _specs[parameter.number.toUpperCase()];
  final unit = parameter.unit.replaceAll(RegExp(r'\s+'), '');
  if (spec == null) return null;
  return unit == spec.csvUnit || (spec.csvUnit == '%' && unit == '1%')
      ? spec
      : null;
}

typedef EditableParameter = ({
  int row,
  SigmaParameter parameter,
  ParameterSpec spec,
});

List<EditableParameter> editableParameters(SigmaCatalog catalog, int axis) {
  final counts = <String, int>{};
  for (final parameter in catalog.parameters) {
    counts.update(
      parameter.number.toUpperCase(),
      (count) => count + 1,
      ifAbsent: () => 1,
    );
  }
  final result = <EditableParameter>[];
  for (final (row, parameter) in catalog.parameters.indexed) {
    final spec = findParameterSpec(catalog.axes[axis], parameter);
    final value = parameter.values[axis];
    if (spec != null &&
        !value.hasDescription &&
        spec.readRaw(value.raw) != null &&
        counts[parameter.number.toUpperCase()] == 1) {
      result.add((row: row, parameter: parameter, spec: spec));
    }
  }
  return result;
}

SigmaCatalog editOfflineParameter(
  SigmaCatalog catalog,
  int axis,
  int row,
  String input,
) {
  final edit = editableParameters(
    catalog,
    axis,
  ).where((item) => item.row == row).firstOrNull;
  if (edit == null) {
    throw const FormatException('이 축에서 범위가 확인된 숫자 파라미터만 편집할 수 있습니다.');
  }
  final error = edit.spec.validationError(input);
  if (error != null) throw FormatException(error);

  final parameter = edit.parameter;
  final values = [...parameter.values];
  values[axis] = SigmaValue.fromCell(input.trim());
  final parameters = [...catalog.parameters];
  parameters[row] = SigmaParameter(
    number: parameter.number,
    name: parameter.name,
    unit: parameter.unit,
    marker: parameter.marker,
    group: parameter.group,
    values: values,
  );
  return SigmaCatalog(axes: catalog.axes, parameters: parameters);
}
