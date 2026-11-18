import '../engineering/parameter_project.dart';
import '../sigma_csv.dart';

const sigmaUsbParameterModel = 'SGD7S-R90A20A';
const usbFeedbackSpeed = 'Feedback speed (raw)';
const usbReferenceSpeed = 'Reference speed (raw)';

// Display precision and units from the supplied Sigma-7 parameter catalog.
const _parameters = <int, (String, int, String, int, bool)>{
  0x000: ('Basic Function Selections 0', 2, '', 0, true),
  0x100: ('Speed Loop Gain', 2, 'Hz', 1, false),
  0x101: ('Speed Loop Integral Time Constant', 2, 'ms', 2, false),
  0x102: ('Position Loop Gain', 2, '/s', 1, false),
  0x103: ('Moment of Inertia Ratio', 2, '%', 0, false),
  0x104: ('Second Speed Loop Gain', 2, 'Hz', 1, false),
  0x105: ('Second Speed Loop Integral Time Constant', 2, 'ms', 2, false),
  0x106: ('Second Position Loop Gain', 2, '/s', 1, false),
  0x109: ('Feedforward', 2, '%', 0, false),
  0x10A: ('Feedforward Filter Time Constant', 2, 'ms', 2, false),
  0x10B: ('Gain Application Switch', 2, '', 0, true),
  0x212: ('Encoder Output Pulses', 4, 'P/Rev', 0, false),
};

ParameterSnapshot parseSigmaUsbParameters(Object? response, int station) {
  if (response
      case {
        'model': sigmaUsbParameterModel,
        'parameters': final List<Object?> records,
      }
      when records.length == _parameters.length) {
    final rows = <SigmaParameter>[];
    final seen = <int>{};
    for (final record in records) {
      if (record case [int number, int raw, int size]
          when _parameters[number]?.$2 == size &&
              raw >= 0 &&
              raw < (1 << (8 * size)) &&
              seen.add(number)) {
        final (name, _, unit, digits, hexadecimal) = _parameters[number]!;
        final id = number.toRadixString(16).toUpperCase().padLeft(3, '0');
        final padded = raw.toString().padLeft(digits + 1, '0');
        final split = padded.length - digits;
        final display = hexadecimal
            ? '0x${raw.toRadixString(16).toUpperCase().padLeft(size * 2, '0')}'
            : digits == 0
            ? padded
            : '${padded.substring(0, split)}.${padded.substring(split)}';
        rows.add(
          SigmaParameter(
            number: 'Pn$id',
            name: name,
            unit: unit,
            marker: '',
            group: 'Pn${id[0]}xx',
            values: [
              SigmaValue.fromCell(
                '$raw：$display',
                register: (sizeBytes: size, btoFlag: null),
              ),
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
