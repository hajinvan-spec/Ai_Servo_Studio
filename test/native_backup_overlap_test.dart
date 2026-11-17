import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_servo_studio/engineering/parameter_file.dart';
import 'package:ai_servo_studio/engineering/parameter_project.dart';
import 'package:ai_servo_studio/engineering/trace_analysis.dart';
import 'package:ai_servo_studio/engineering/trace_overlap.dart';
import 'package:flutter_test/flutter_test.dart';

const _backup =
    'File-Spec,2\r\nFileType,User Parameters Data File\r\n'
    'SERVO-TYPE,SGD7S-120A20A\r\nAXIS-NUM,1\r\nUserPrmCnt,3\r\n'
    'UserPrm,100,400,2,0\r\nUserPrm,A12,-2,4,1\r\nUserPrm,B26,4279238398,4,0\r\n';

void main() {
  test(
    'reads signed and unsigned backup words and round-trips register metadata',
    () {
      final catalog = parseParameterFile((
        name: 'backup.USRS',
        bytes: Uint8List.fromList([
          ...ascii.encode(_backup),
          ...ascii.encode('Comment,'),
          0x82,
          0xa0,
          0x0a,
        ]),
      ));
      expect(catalog.axes.single.model, 'SGD7S-120A20A');
      expect(catalog.parameters.map((row) => row.number), [
        'Pn100',
        'PnA12',
        'PnB26',
      ]);
      expect(catalog.parameters[1].values.single.raw, '-2');
      expect(catalog.parameters[2].values.single.raw, '4279238398');
      final baseline = ParameterSnapshot('base.usrs', catalog);
      final different = ParameterSnapshot(
        'edited.usrs',
        parseSigmaUsrs(
          ascii.encode(_backup.replaceFirst('400,2,0', '500,2,1')),
        ),
      );
      final project = ParameterProject(
        name: 'demo',
        baseline: baseline,
        candidate: different,
      );
      final restored = ParameterProject.decode(project.encode());
      final change = compareParameterAxes(
        restored.baseline.catalog,
        0,
        restored.candidate!.catalog,
        0,
      ).single;
      expect(change.parameter.number, 'Pn100');
      expect(change.before!.register, (sizeBytes: 2, btoFlag: 0));
      expect(change.after!.register, (sizeBytes: 2, btoFlag: 1));
      expect(change.after!.raw, '500');
    },
  );

  test('rejects unsupported, truncated or invalid backup data', () {
    for (final source in [
      _backup.replaceFirst('File-Spec,2', 'File-Spec,8'),
      _backup.replaceFirst('AXIS-NUM,1', 'AXIS-NUM,2'),
      _backup.replaceFirst('UserPrmCnt,3', 'UserPrmCnt,4'),
      _backup.replaceFirst('B26,', 'A12,'),
      _backup.replaceFirst('400,2,0', '65536,2,0'),
      _backup.replaceFirst('-2,4,1', '-2,4,9'),
    ]) {
      expect(() => parseSigmaUsrs(ascii.encode(source)), throwsFormatException);
    }
  });

  test('matches only unambiguous channels and uses recorded times on a common scale', () {
    final captures = <TraceCapture>[
      (
        name: 'before.std',
        recording: TraceRecording(
          [-0.1, 0, 0.1],
          {
            'Feedback Speed · DataTrace1 [min-1]': [0, 3, 4],
            'Torque [Nm]': [1, 1, 1],
            'Position(#1) [mm]': [0, 0, 0],
            'Position(#2) [mm]': [0, 0, 0],
          },
          10,
        ),
      ),
      (
        name: 'after.csv',
        recording: TraceRecording(
          [0, 0.2, 0.4],
          {
            'Feedback Speed(#1) [min-1]': [0, 6, 8],
            'Torque [%]': [1, 1, 1],
            'Position [mm]': [0, 0, 0],
          },
          5,
        ),
      ),
    ];
    final matches = overlapChannels(captures);
    expect(matches.length, 1);
    expect(matches.single.keys, [
      'Feedback Speed · DataTrace1 [min-1]',
      'Feedback Speed(#1) [min-1]',
    ]);
    final curves = buildTraceOverlap((
      captures: captures,
      channel: matches.single,
    ));
    expect(curves[0].points.first.timeMs, -100);
    expect(curves[1].points.last.timeMs, 400);
    expect(curves[0].rms, closeTo(2.8867513459, 1e-10));
    expect(curves[1].peakToPeak, 8);
  });
}
