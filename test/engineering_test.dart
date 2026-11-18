import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:ai_servo_studio/engineering/parameter_project.dart';
import 'package:ai_servo_studio/engineering/step_response.dart';
import 'package:ai_servo_studio/engineering/trace_analysis.dart';
import 'package:ai_servo_studio/sigma_csv.dart';
import 'package:flutter_test/flutter_test.dart';

SigmaCatalog _catalog(String model, String rows) => parseSigmaCsv(
  utf8.encode(' ,No.,Name,Unit,$model,$model\n ,No.,Name,Unit,A,B\n$rows'),
);

void main() {
  test(
    'USB trace CSV keeps irregular host times and rejects unordered times',
    () {
      const rows =
          '0,0\n0.1,1\n0.202,2\n0.28,3\n0.4,4\n0.51,5\n0.61,6\n0.71,7\n';
      final trace = parseTraceCsv(utf8.encode('usb_time_s,speed\n$rows'));
      expect(trace.isHostSampled, isTrue);
      expect(trace.seconds[2], 0.202);
      expect(trace.channels['speed']!.last, 7);
      expect(
        () => parseTraceCsv(utf8.encode('time_s,speed\n$rows')),
        throwsFormatException,
      );
      expect(
        () => parseTraceCsv(
          utf8.encode('usb_time_s,speed\n${rows.replaceFirst('0.28', '0.19')}'),
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'project and regenerated CSV preserve all values from the real export',
    () async {
      final original = parseSigmaCsv(await File(sigmaAssetPath).readAsBytes());
      final snapshot = ParameterSnapshot('original.csv', original);
      final project = ParameterProject(
        name: '현장 A',
        baseline: snapshot,
        candidate: snapshot,
      );
      final restored = ParameterProject.decode(project.encode());
      expect(restored.name, '현장 A');
      expect(restored.baseline.source, 'original.csv');
      expect(restored.candidate!.catalog.parameters.length, 950);
      expect(
        compareParameterAxes(original, 0, restored.baseline.catalog, 0),
        isEmpty,
      );

      final exported = parseSigmaCsv(utf8.encode(restored.baseline.toCsv()));
      expect(exported.axes.single.model, original.axes.single.model);
      expect(exported.axes.single.name, original.axes.single.name);
      expect(
        exported.parameters.map((p) => p.values.single.csvText),
        original.parameters.map((p) => p.values.single.csvText),
      );
    },
  );

  test(
    'project stores selected axes and differences preserve full number keys',
    () {
      final base = _catalog(
        '0001-MODEL',
        [
          ',Pn100,Gain,Hz,100,0040',
          ',25-PnA4A.0,Bank,－,0,0：off',
          ',Pn102,Removed,－,0010,0012',
        ].join('\n'),
      );
      final candidate = _catalog(
        '0002-MODEL',
        [
          ',Pn100,Gain,Hz,0041,0050',
          ',25-PnA4A.0,Bank,－,0：disabled,1',
          ',Pn103,Added,－,0000,0001',
        ].join('\n'),
      );
      final restored = ParameterProject.decode(
        ParameterProject(
          name: 'test',
          baseline: ParameterSnapshot('before.csv', base),
          baselineAxis: 1,
          candidate: ParameterSnapshot('after.csv', candidate),
        ).encode(),
      );
      final changes = compareParameterAxes(
        restored.baseline.catalog,
        restored.baselineAxis,
        restored.candidate!.catalog,
        restored.candidateAxis,
      );
      expect(changes.map((p) => p.parameter.number), [
        'Pn100',
        '25-PnA4A.0',
        'Pn102',
        'Pn103',
      ]);
      expect(changes.map((p) => p.kind), [
        ParameterDifferenceKind.value,
        ParameterDifferenceKind.metadata,
        ParameterDifferenceKind.removed,
        ParameterDifferenceKind.added,
      ]);
      expect(changes.first.before!.raw, '0040');
      expect(changes.first.after!.raw, '0041');
    },
  );

  test('project rejects unsupported versions, invalid axes and incompatible comparisons', () {
    final a = _catalog('0001-MODEL', ',Pn100,Gain,Hz,1,2');
    final b = _catalog('0001-OTHER', ',Pn100,Gain,Hz,1,2');
    final duplicate = _catalog(
      'MODEL',
      ',Pn100,Gain,Hz,1,2\n,Pn100,Duplicate,Hz,3,4',
    );
    expect(() => compareParameterAxes(a, 0, b, 0), throwsFormatException);
    expect(
      () => compareParameterAxes(a, 0, duplicate, 0),
      throwsFormatException,
    );
    final data = ParameterProject(
      name: 'n',
      baseline: ParameterSnapshot('a.csv', a),
    ).encode();
    expect(
      () => ParameterProject.decode(
        data.replaceFirst('"version":1', '"version":2'),
      ),
      throwsFormatException,
    );
    expect(
      () => ParameterProject.decode(
        data.replaceFirst('"baselineAxis":0', '"baselineAxis":5'),
      ),
      throwsFormatException,
    );
  });

  test(
    'Hann FFT and full-record statistics recover a known sine with a DC offset',
    () {
      final data = [
        'time_s,speed_rpm,torque_pct',
        for (var i = 0; i < 128; i++)
          '${i / 128},${3 + 2 * math.sin(2 * math.pi * 16 * i / 128)},5',
      ].join('\n');
      final trace = parseTraceCsv(utf8.encode(data));
      expect(trace.sampleRateHz, closeTo(128, 1e-9));
      final signal = analyzeTraceChannel(
        trace.channels['speed_rpm']!,
        trace.sampleRateHz,
      );
      expect(signal.mean, closeTo(3, 1e-12));
      expect(signal.rms, closeTo(math.sqrt(11), 1e-12));
      expect(signal.peakToPeak, closeTo(4, 1e-12));
      expect(signal.dominant!.frequencyHz, closeTo(16, 1e-12));
      expect(signal.dominant!.amplitude, closeTo(2, 1e-4));
      final constant = analyzeTraceChannel(
        trace.channels['torque_pct']!,
        trace.sampleRateHz,
      );
      expect(constant.dominant, isNull);
      expect(constant.rms, closeTo(5, 1e-12));
    },
  );

  test(
    'trace rejects irregular or nonnumeric samples and reports FFT truncation',
    () {
      final invalid = utf8.encode(
        'time_s,value\n0,0\n1,1\n2,2\n3,3\n4,4\n5,5\n6,6\n8,8',
      );
      expect(() => parseTraceCsv(invalid), throwsFormatException);
      expect(
        () => parseTraceCsv(
          utf8.encode('time_s,value\n0,0\n1,1\n2,2\n3,3\n4,4\n5,NaN\n6,6\n7,7'),
        ),
        throwsFormatException,
      );
      final truncated = analyzeTraceChannel([
        for (var i = 0; i < 19; i++) i.toDouble(),
      ], 16);
      expect(truncated.fftSamples, 16);
      expect(truncated.mean, closeTo(9, 1e-12));
    },
  );

  test('step model handles underdamped, critical and overdamped cases', () {
    final under = simulateStepResponse(naturalFrequencyHz: 3, damping: 0.5);
    expect(under.samples.first.value, closeTo(0, 1e-12));
    expect(under.overshootPercent, closeTo(16.30335, 1e-5));
    expect(under.settlingSeconds, isNotNull);
    expect(under.samples.last.value, closeTo(1, 1e-7));
    for (final damping in [1.0, 2.0]) {
      final response = simulateStepResponse(
        naturalFrequencyHz: 3,
        damping: damping,
      );
      expect(response.overshootPercent, 0);
      for (var i = 1; i < response.samples.length; i++) {
        expect(
          response.samples[i].value,
          greaterThanOrEqualTo(response.samples[i - 1].value),
        );
      }
    }
    final unsettled = simulateStepResponse(
      naturalFrequencyHz: 0.5,
      damping: 0.05,
    );
    expect(unsettled.settlingSeconds, isNull);
    expect(
      () => simulateStepResponse(naturalFrequencyHz: 0, damping: 0.5),
      throwsArgumentError,
    );
  });
}
