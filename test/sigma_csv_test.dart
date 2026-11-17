import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ai_servo_studio/sigma_csv.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'parses all data rows and preserves values from the supplied export',
    () async {
      final catalog = parseSigmaCsv(await File(sigmaAssetPath).readAsBytes());
      final axis = catalog.axes.single;
      expect(axis.model, '0001-SGDXS-R70A40A***');
      expect(axis.name, 'Axis A');
      expect(catalog.parameters, hasLength(950));
      expect(
        catalog.parameters.where((p) => p.values.single.hasDescription),
        hasLength(512),
      );

      final parameters = {for (final p in catalog.parameters) p.number: p};
      final direction = parameters['Pn000.0']!.values.single;
      expect(direction.raw, '0');
      expect(direction.display, 'Use CCW as the forward direction.');
      expect(direction.csvText, '0：Use CCW as the forward direction.');

      final padded = parameters['Pn034']!.values.single;
      expect(padded.raw, '00000000');
      expect(padded.display, '00000000');
      expect(parameters['Pn030']!.values.single.raw, 'C0A80101');
      expect(parameters['Pn100']!.unit, '0.1Hz');
      expect(parameters['Pn100']!.values.single.raw, '400');

      final multiline = parameters['Pn02F.0']!.values.single;
      expect(
        multiline.display,
        contains('-200A: Do not perform rapid discharge.\n-SERVOPACK'),
      );
      expect(parameters['Pn006.0-1']!.group, 'Pn0xx');
      expect(parameters['25-PnA4A.7-15']!.group, 'PnAxx');
      expect(parameters['E3-PnBC6']!.values.single.raw, '00000000 H');
      expect(parameters['E3-PnBC6']!.values.single.display, 'APOS');
    },
  );

  test(
    'handles extra axes and keeps text after the first full-width colon',
    () {
      final catalog = parseSigmaCsv(
        utf8.encode(
          '\uFEFF ,No.,Name,Unit,model A,,model B\r\n'
          ' ,No.,Name,Unit,Axis A,Axis B,Axis A\r\n'
          ',Pn020,"Label, ""quoted""",－,01：First：detail,0000,\r\n',
        ),
      );
      expect(catalog.axes.map((axis) => axis.model), [
        'model A',
        'model A',
        'model B',
      ]);
      expect(catalog.axes.map((axis) => axis.name), [
        'Axis A',
        'Axis B',
        'Axis A',
      ]);
      final row = catalog.parameters.single;
      expect(row.name, 'Label, "quoted"');
      expect(row.values.map((value) => value.raw), ['01', '0000', '']);
      expect(row.values.map((value) => value.display), [
        'First：detail',
        '0000',
        '',
      ]);
    },
  );

  test(
    'reports unsupported headers, inconsistent records and invalid UTF-8',
    () {
      const header = ' ,No.,Name,Unit,model\n ,No.,Name,Unit,Axis A\n';
      expect(
        () => parseSigmaCsv(utf8.encode('id,name,value\n')),
        throwsFormatException,
      );
      expect(
        () => parseSigmaCsv(utf8.encode('$header,Pn001,Name,－\n')),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('레코드 3'),
          ),
        ),
      );
      expect(
        () => parseSigmaCsv(Uint8List.fromList([0xff])),
        throwsFormatException,
      );
    },
  );
}
