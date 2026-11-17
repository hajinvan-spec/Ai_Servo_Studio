import 'dart:convert';
import 'dart:io';

import 'package:ai_servo_studio/engineering/parameter_project.dart';
import 'package:ai_servo_studio/engineering/parameter_spec.dart';
import 'package:ai_servo_studio/engineering/trace_analysis.dart';
import 'package:ai_servo_studio/engineering/sigmawin_trace.dart';
import 'package:ai_servo_studio/sigma_csv.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'manual-backed ranges and scales match all nine rows in the actual export',
    () async {
      final catalog = parseSigmaCsv(await File(sigmaAssetPath).readAsBytes());
      final entries = editableParameters(catalog, 0);
      expect(entries.map((item) => item.parameter.number), [
        'Pn100',
        'Pn101',
        'Pn102',
        'Pn103',
        'Pn104',
        'Pn105',
        'Pn106',
        'Pn109',
        'Pn10A',
      ]);
      final specs = {
        for (final entry in entries) entry.parameter.number: entry.spec,
      };
      expect(specs['Pn100']!.toPhysical(400), '40.0 Hz');
      expect(specs['Pn101']!.toPhysical(15), '0.15 ms');
      expect(specs['Pn102']!.toPhysical(400), '40.0 s⁻¹');
      expect(specs['Pn103']!.maxRaw, 65535);
      expect(specs['Pn109']!.validationError('100'), isNull);
      expect(specs['Pn109']!.validationError('101'), contains('0~100'));
      expect(specs['Pn10A']!.maxRaw, 6400);
    },
  );

  test('edits validated candidate values without changing the baseline or another axis', () {
    final catalog = parseSigmaCsv(
      utf8.encode(
        ' ,No.,Name,Unit,0001-SGDXS-R70A40A***,SGDXS-R70A40A\n'
        ' ,No.,Name,Unit,Axis A,Axis B\n'
        ',Pn100,Speed Loop Gain,0.1Hz,400,250\n'
        ',Pn101,Speed Loop Integral Time Constant,wrong-unit,2000,2000\n'
        ',Pn109,Feedforward,%,0,0：off\n',
      ),
    );
    expect(editableParameters(catalog, 1).map((entry) => entry.row), [0]);
    for (final input in ['9', '20001', '0x100', '10.1']) {
      expect(
        () => editOfflineParameter(catalog, 0, 0, input),
        throwsFormatException,
      );
    }
    expect(
      () => editOfflineParameter(catalog, 0, 1, '2000'),
      throwsFormatException,
    );
    final candidate = editOfflineParameter(catalog, 1, 0, '00010');
    expect(catalog.parameters.first.values[1].raw, '250');
    expect(candidate.parameters.first.values.map((v) => v.raw), [
      '400',
      '00010',
    ]);
    expect(
      compareParameterAxes(catalog, 1, candidate, 1).single.after!.raw,
      '00010',
    );
  });

  test('model and duplicate rows must be unambiguous to offer edits', () {
    final catalog = parseSigmaCsv(
      utf8.encode(
        ' ,No.,Name,Unit,SGDXS-R70AA0A,SGDXS-R70A40A\n'
        ' ,No.,Name,Unit,A,B\n'
        ',Pn100,Speed Loop Gain,0.1Hz,400,250\n'
        ',Pn100,Duplicate,0.1Hz,400,250\n',
      ),
    );
    expect(
      findParameterSpec(catalog.axes.first, catalog.parameters.first),
      isNull,
    );
    expect(editableParameters(catalog, 1), isEmpty);
  });

  test(
    'mapped CSV uses explicit header, first sample, channel and time scale',
    () {
      final table = readTraceCsv(
        utf8.encode(
          [
            'Session,Example fixture',
            'Notes,Feedback Speed,Elapsed',
            ',rpm,ms',
            for (var i = 0; i < 8; i++) 'unused,${i * 3},${i * 2}',
          ].join('\r\n'),
        ),
      );
      expect(table.portableMapping, isNull);
      final mapping = (
        header: 1,
        firstSample: 3,
        timeColumn: 2,
        timeUnit: TraceTimeUnit.milliseconds,
        channels: [1],
      );
      final recording = mapTraceCsv((table: table, mapping: mapping));
      expect(recording.sampleRateHz, closeTo(500, 1e-8));
      expect(recording.seconds.last, closeTo(0.014, 1e-10));
      expect(recording.channels['Feedback Speed']!.last, 21);
      expect(
        () => mapTraceCsv((
          table: table,
          mapping: (
            header: 1,
            firstSample: 2,
            timeColumn: 2,
            timeUnit: TraceTimeUnit.milliseconds,
            channels: [1],
          ),
        )),
        throwsFormatException,
      );
    },
  );

  test(
    'SigmaWin+ paired STD and graph CSV agree on time and recorded samples',
    () {
      TraceRecording? read(String text) =>
          parseSigmaWinTrace(readTraceCsv(utf8.encode(text)));
      final std = [
        'File-Spec,17',
        'FileType,Trace Data File',
        'MeasureAxisNum,1',
        'SamplingCycle,125',
        'SettingCycle,1440',
        'DataSize,12',
        'DataTrace1,4,R0,G0,B0,1,Feedback Speed,[min-1]',
        'DataTrace1-TraceSize,12',
        'DataTrace1-TraceData[000],0,1,2,3,4,5,6,7,8,9',
        'DataTrace1-TraceData[001],10,11',
        'DataTrace2-TraceSize,0',
      ].join('\r\n');
      final graph = [
        '[Make the time]',
        '2025-01-01',
        '',
        '[TRACE DATA]',
        ',TRACE1(#1),TRACE2(#1)',
        'Time,Feedback Speed(#1),Unsetting(#1)',
        '[ms],[min-1],-',
        for (var i = 0; i < 12; i++) '${i * 180},$i,',
      ].join('\r\n');
      final a = read(std)!;
      final b = read(graph)!;
      expect(a.channels.keys.single, 'Feedback Speed · DataTrace1 [min-1]');
      expect(b.channels.keys.single, 'Feedback Speed(#1) [min-1]');
      expect(a.channels.values.single, b.channels.values.single);
      expect(a.sampleRateHz, closeTo(b.sampleRateHz, 1e-12));
      expect(a.seconds.last, closeTo(1.98, 1e-12));
      expect(b.seconds.last, closeTo(a.seconds.last, 1e-12));
      expect(
        () => read(
          std.replaceFirst(
            'DataTrace1-TraceData[001]',
            'DataTrace1-TraceData[002]',
          ),
        ),
        throwsFormatException,
      );
      expect(
        () => read(std.replaceFirst('File-Spec,17', 'File-Spec,18')),
        throwsFormatException,
      );
      expect(
        () => read(graph.replaceFirst('[ms]', '[hours]')),
        throwsFormatException,
      );
    },
  );
}
