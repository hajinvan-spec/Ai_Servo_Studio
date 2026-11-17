import 'dart:math' as math;

import 'trace_analysis.dart';

typedef TraceCapture = ({String name, TraceRecording recording});
typedef OverlapChannel = ({String label, List<String> keys});
typedef OverlapPoint = ({double timeMs, double value});
typedef OverlapSeries = ({
  String name,
  List<OverlapPoint> points,
  double rms,
  double peakToPeak,
});

final _unit = RegExp(r'\s+(\[[^\]]+\])$');
final _address = RegExp(r'(?:\(#\d+\)|\s+·\s+(?:DataTrace|I/Otrace)\d+)$');

(String, String) _identity(String label) {
  final unit = _unit.firstMatch(label)?.group(1) ?? '';
  final name = label.replaceFirst(_unit, '').replaceFirst(_address, '').trim();
  return (name.toLowerCase(), unit.toLowerCase());
}

List<OverlapChannel> overlapChannels(List<TraceCapture> captures) {
  if (captures.isEmpty) return const [];
  final indexes = [
    for (final capture in captures) _unambiguousChannels(capture.recording),
  ];
  return [
    for (final entry in indexes.first.entries)
      if (indexes.every((index) => index.containsKey(entry.key)))
        (
          label: entry.value,
          keys: [for (final index in indexes) index[entry.key]!],
        ),
  ];
}

Map<(String, String), String> _unambiguousChannels(TraceRecording recording) {
  final keys = <(String, String), String>{};
  final duplicates = <(String, String)>{};
  for (final channel in recording.channels.keys) {
    final identity = _identity(channel);
    if (keys.containsKey(identity)) duplicates.add(identity);
    keys[identity] = channel;
  }
  for (final key in duplicates) {
    keys.remove(key);
  }
  return keys;
}

List<OverlapSeries> buildTraceOverlap(
  ({List<TraceCapture> captures, OverlapChannel channel}) input,
) => [
  for (final (i, capture) in input.captures.indexed)
    _series(capture, input.channel.keys[i]),
];

OverlapSeries _series(TraceCapture capture, String key) {
  final time = capture.recording.seconds;
  final samples = capture.recording.channels[key]!;
  var min = samples.first;
  var max = samples.first;
  for (final sample in samples) {
    min = math.min(min, sample);
    max = math.max(max, sample);
  }
  final scale = math.max(min.abs(), max.abs());
  var squares = 0.0;
  if (scale > 0) {
    for (final sample in samples) {
      final normalized = sample / scale;
      squares += normalized * normalized;
    }
  }
  // Keep the endpoints and extremes of each bucket while calculating metrics
  // from the original samples.
  final stride = math.max(1, (samples.length / 2048).ceil());
  final points = <OverlapPoint>[];
  void append(int index) =>
      points.add((timeMs: time[index] * 1000, value: samples[index]));
  append(0);
  for (var start = 1; start < samples.length - 1; start += stride) {
    var low = start;
    var high = start;
    final end = math.min(start + stride, samples.length - 1);
    for (var i = start + 1; i < end; i++) {
      if (samples[i] < samples[low]) low = i;
      if (samples[i] > samples[high]) high = i;
    }
    append(math.min(low, high));
    if (low != high) append(math.max(low, high));
  }
  append(samples.length - 1);
  return (
    name: capture.name,
    points: points,
    rms: math.sqrt(squares / samples.length) * scale,
    peakToPeak: max - min,
  );
}
