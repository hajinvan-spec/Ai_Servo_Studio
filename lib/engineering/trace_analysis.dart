import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:csv/csv.dart';

class TraceRecording {
  const TraceRecording(this.seconds, this.channels, this.sampleRateHz);

  final List<double> seconds;
  final Map<String, List<double>> channels;
  final double sampleRateHz;
}

/// Portable interchange format. Column 1 is time in seconds; channels are numeric.
TraceRecording parseTraceCsv(Uint8List bytes) {
  final rows = Csv(
    autoDetect: false,
    dynamicTyping: false,
  ).decode(utf8.decode(bytes));
  if (rows.length < 9 ||
      rows.first.length < 2 ||
      rows.first.first != 'time_s') {
    throw const FormatException('time_s 헤더, 숫자 채널과 최소 8개의 샘플이 필요합니다.');
  }
  if (rows.length > 262145 || rows.first.length > 17) {
    throw const FormatException('최대 16개 채널, 262144개 샘플을 지원합니다.');
  }
  final names = rows.first
      .skip(1)
      .cast<String>()
      .map((name) => name.trim())
      .toList();
  if (names.any((name) => name.isEmpty) ||
      names.toSet().length != names.length) {
    throw const FormatException('채널 이름은 비어 있거나 중복될 수 없습니다.');
  }
  final times = <double>[];
  final channels = [for (final _ in names) <double>[]];
  for (var i = 1; i < rows.length; i++) {
    final row = rows[i];
    if (row.length != names.length + 1) {
      throw FormatException('레코드 ${i + 1}의 열 개수가 다릅니다.');
    }
    for (var j = 0; j < row.length; j++) {
      final value = double.tryParse(row[j] as String);
      if (value == null || !value.isFinite) {
        throw FormatException('레코드 ${i + 1}, 열 ${j + 1}에 유한한 숫자가 필요합니다.');
      }
      (j == 0 ? times : channels[j - 1]).add(value);
    }
  }
  final interval = (times.last - times.first) / (times.length - 1);
  final sampleRate = 1 / interval;
  if (interval <= 0 || !sampleRate.isFinite || sampleRate <= 0) {
    throw const FormatException('시간은 앞에서 뒤로 증가해야 합니다.');
  }
  for (var i = 1; i < times.length; i++) {
    if ((times[i] - times[i - 1] - interval).abs() > interval * 0.01) {
      throw const FormatException('FFT에는 균일한 샘플 간격이 필요합니다 (허용 편차 1%).');
    }
  }
  return TraceRecording(
    List.unmodifiable(times),
    Map.unmodifiable({
      for (var i = 0; i < names.length; i++)
        names[i]: List<double>.unmodifiable(channels[i]),
    }),
    sampleRate,
  );
}

typedef SpectrumBin = ({double frequencyHz, double amplitude});

class TraceAnalysis {
  const TraceAnalysis({
    required this.mean,
    required this.rms,
    required this.peakToPeak,
    required this.spectrum,
    required this.dominant,
    required this.fftSamples,
  });

  final double mean;
  final double rms;
  final double peakToPeak;
  final List<SpectrumBin> spectrum;
  final SpectrumBin? dominant;
  final int fftSamples;
}

TraceAnalysis analyzeTraceChannel(List<double> samples, double sampleRateHz) {
  if (samples.length < 8 || sampleRateHz <= 0 || !sampleRateHz.isFinite) {
    throw ArgumentError(
      'At least eight samples and a finite sample rate are required.',
    );
  }
  var min = double.infinity;
  var max = double.negativeInfinity;
  var scale = 0.0;
  for (final sample in samples) {
    if (!sample.isFinite) throw ArgumentError('Samples must be finite.');
    min = math.min(min, sample);
    max = math.max(max, sample);
    scale = math.max(scale, sample.abs());
  }
  final normalization = scale == 0 ? 1.0 : scale;
  var sum = 0.0;
  var squares = 0.0;
  for (final sample in samples) {
    final v = sample / normalization;
    sum += v;
    squares += v * v;
  }
  final n = 1 << (samples.length.bitLength - 1);
  final real = Float64List(n);
  final imag = Float64List(n);
  var windowSum = 0.0;
  var fftMean = 0.0;
  for (var i = 0; i < n; i++) {
    fftMean += samples[i] / normalization;
  }
  fftMean /= n;
  for (var i = 0; i < n; i++) {
    final weight = 0.5 * (1 - math.cos(2 * math.pi * i / (n - 1)));
    real[i] = (samples[i] / normalization - fftMean) * weight;
    windowSum += weight;
  }

  for (var i = 1, j = 0; i < n; i++) {
    var bit = n >> 1;
    while ((j & bit) != 0) {
      j ^= bit;
      bit >>= 1;
    }
    j ^= bit;
    if (i < j) {
      final swap = real[i];
      real[i] = real[j];
      real[j] = swap;
    }
  }
  for (var width = 2; width <= n; width *= 2) {
    final half = width ~/ 2;
    for (var k = 0; k < half; k++) {
      final angle = -2 * math.pi * k / width;
      final wr = math.cos(angle);
      final wi = math.sin(angle);
      for (var left = k; left < n; left += width) {
        final right = left + half;
        final tr = wr * real[right] - wi * imag[right];
        final ti = wr * imag[right] + wi * real[right];
        real[right] = real[left] - tr;
        imag[right] = imag[left] - ti;
        real[left] += tr;
        imag[left] += ti;
      }
    }
  }
  final bins = <SpectrumBin>[];
  SpectrumBin? dominant;
  for (var i = 1; i <= n ~/ 2; i++) {
    final magnitude = math.sqrt(real[i] * real[i] + imag[i] * imag[i]);
    final amplitude =
        magnitude / windowSum * (i == n ~/ 2 ? 1 : 2) * normalization;
    final bin = (frequencyHz: i / n * sampleRateHz, amplitude: amplitude);
    bins.add(bin);
    if (amplitude > 0 && (dominant == null || amplitude > dominant.amplitude)) {
      dominant = bin;
    }
  }
  return TraceAnalysis(
    mean: sum / samples.length * normalization,
    rms: math.sqrt(squares / samples.length) * normalization,
    peakToPeak: max - min,
    spectrum: List.unmodifiable(bins),
    dominant: dominant,
    fftSamples: n,
  );
}
