import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:csv/csv.dart';

class TraceRecording {
  const TraceRecording(
    this.seconds,
    this.channels,
    this.sampleRateHz, {
    this.isHostSampled = false,
  });

  final List<double> seconds;
  final Map<String, List<double>> channels;
  final double sampleRateHz;
  final bool isHostSampled;
}

enum TraceTimeUnit {
  seconds('s', 1),
  milliseconds('ms', 1000),
  microseconds('µs', 1000000);

  const TraceTimeUnit(this.symbol, this.perSecond);
  final String symbol;
  final int perSecond;
}

typedef TraceCsvMapping = ({
  int header,
  int firstSample,
  int timeColumn,
  TraceTimeUnit timeUnit,
  List<int> channels,
});

class TraceCsvTable {
  TraceCsvTable._(this.rows);

  final List<List<String>> rows;

  TraceCsvMapping? get portableMapping {
    final header = rows.indexWhere((row) => !_isBlank(row));
    if (header < 0 || !{'time_s', 'usb_time_s'}.contains(rows[header].first)) {
      return null;
    }
    return (
      header: header,
      firstSample: header + 1,
      timeColumn: 0,
      timeUnit: TraceTimeUnit.seconds,
      channels: [for (var i = 1; i < rows[header].length; i++) i],
    );
  }
}

TraceCsvTable readTraceCsv(Uint8List bytes) {
  final String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException {
    throw const FormatException('트레이스 파일을 UTF-8 CSV로 저장한 뒤 다시 여세요.');
  }
  final rows = Csv(autoDetect: false, skipEmptyLines: false).decode(text);
  if (rows.length > 262200) {
    throw const FormatException('262144개 이하의 샘플을 가져올 수 있습니다.');
  }
  if (rows.isEmpty || rows.every(_isBlank)) {
    throw const FormatException('CSV에 읽을 데이터가 없습니다.');
  }
  return TraceCsvTable._([for (final row in rows) row.cast<String>()]);
}

bool _isBlank(List<dynamic> row) =>
    row.every((value) => (value as String).trim().isEmpty);

/// Portable trace CSV with time in seconds in the first column.
TraceRecording parseTraceCsv(Uint8List bytes) {
  final table = readTraceCsv(bytes);
  final mapping = table.portableMapping;
  if (mapping == null) {
    throw const FormatException('첫 열에 time_s 또는 usb_time_s 헤더가 필요합니다.');
  }
  return mapTraceCsv((table: table, mapping: mapping));
}

TraceRecording mapTraceCsv(
  ({TraceCsvTable table, TraceCsvMapping mapping}) input,
) {
  final rows = input.table.rows;
  final mapping = input.mapping;
  if (mapping.header < 0 ||
      mapping.firstSample <= mapping.header ||
      mapping.firstSample >= rows.length ||
      mapping.channels.isEmpty ||
      mapping.channels.length > 16) {
    throw const FormatException('헤더, 첫 샘플과 1~16개 채널을 확인하세요.');
  }
  final header = rows[mapping.header];
  final columns = [mapping.timeColumn, ...mapping.channels];
  if (columns.toSet().length != columns.length ||
      columns.any((column) => column < 0 || column >= header.length)) {
    throw const FormatException('시간 열과 채널 열을 각각 지정하세요.');
  }

  final isHostSampled = header[mapping.timeColumn] == 'usb_time_s';
  final names = [for (final column in mapping.channels) header[column].trim()];
  if (names.any((name) => name.isEmpty) ||
      names.toSet().length != names.length) {
    throw const FormatException('선택한 채널의 헤더는 비어 있거나 중복될 수 없습니다.');
  }
  final times = <double>[];
  final channels = [for (final _ in names) <double>[]];
  for (var i = mapping.firstSample; i < rows.length; i++) {
    final row = rows[i];
    if (_isBlank(row)) continue;
    if (row.length != header.length) {
      throw FormatException('CSV 레코드 ${i + 1}의 열 개수가 헤더와 다릅니다.');
    }
    for (final (index, column) in columns.indexed) {
      final value = double.tryParse(row[column]);
      if (value == null || !value.isFinite) {
        throw FormatException(
          'CSV 레코드 ${i + 1}, 열 ${column + 1}에 유한한 숫자가 필요합니다.',
        );
      }
      if (index == 0) {
        times.add(value / mapping.timeUnit.perSecond);
      } else {
        channels[index - 1].add(value);
      }
    }
  }
  if (times.length < 8 || times.length > 262144) {
    throw const FormatException('8~262144개의 샘플이 필요합니다.');
  }
  final interval = (times.last - times.first) / (times.length - 1);
  final sampleRate = 1 / interval;
  if (interval <= 0 || !sampleRate.isFinite || sampleRate <= 0) {
    throw const FormatException('시간은 앞에서 뒤로 증가해야 합니다.');
  }
  for (var i = 1; i < times.length; i++) {
    final step = times[i] - times[i - 1];
    if (step <= 0) {
      throw const FormatException('시간은 앞에서 뒤로 증가해야 합니다.');
    }
    if (!isHostSampled && (step - interval).abs() > interval * 0.01) {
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
    isHostSampled: isHostSampled,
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
