import 'trace_analysis.dart';

/// Reads the SigmaWin+ trace graph CSV and the observed single-axis STD v17.
TraceRecording? parseSigmaWinTrace(TraceCsvTable table) {
  final rows = table.rows;
  final first = rows.firstWhere(
    (row) => row.any((cell) => cell.trim().isNotEmpty),
  );
  if (first.first == 'File-Spec') return _readStd(rows);
  if (first.first == '[Make the time]' ||
      rows.any((row) => row.length == 1 && row.single == '[TRACE DATA]')) {
    return _readGraphExport(table);
  }
  return null;
}

TraceRecording _readGraphExport(TraceCsvTable table) {
  final rows = table.rows;
  final marker = rows.indexWhere(
    (row) => row.length == 1 && row.single == '[TRACE DATA]',
  );
  if (marker < 0 || marker + 4 >= rows.length) {
    throw const FormatException('SigmaWin+ CSV에서 [TRACE DATA] 블록을 찾을 수 없습니다.');
  }
  final header = rows[marker + 2];
  final units = rows[marker + 3];
  if (header.length < 2 ||
      header.first != 'Time' ||
      units.length != header.length) {
    throw const FormatException('SigmaWin+ CSV의 시간과 채널 헤더를 확인하세요.');
  }
  final timeUnit = switch (units.first.trim().toLowerCase()) {
    '[s]' => TraceTimeUnit.seconds,
    '[ms]' => TraceTimeUnit.milliseconds,
    '[us]' || '[µs]' || '[μs]' => TraceTimeUnit.microseconds,
    _ => throw const FormatException('SigmaWin+ CSV의 시간 단위를 확인하세요.'),
  };
  final unsetting = RegExp(r'^Unsetting(?:\(#\d+\))?$', caseSensitive: false);
  final channels = [
    for (var i = 1; i < header.length; i++)
      if (header[i].trim().isNotEmpty && !unsetting.hasMatch(header[i].trim()))
        i,
  ];
  final trace = mapTraceCsv((
    table: table,
    mapping: (
      header: marker + 2,
      firstSample: marker + 4,
      timeColumn: 0,
      timeUnit: timeUnit,
      channels: channels,
    ),
  ));
  return TraceRecording(
    trace.seconds,
    Map.unmodifiable({
      for (final (index, entry) in trace.channels.entries.indexed)
        _channelLabel(entry.key, units[channels[index]]): entry.value,
    }),
    trace.sampleRateHz,
  );
}

TraceRecording _readStd(List<List<String>> rows) {
  final headers = <String, List<String>>{};
  final chunks = <String, List<(int, List<String>)>>{};
  final chunkKey = RegExp(
    r'^((?:DataTrace|I/Otrace)[1-4])-TraceData\[(\d+)\]$',
  );
  for (final row in rows.where((row) => row.isNotEmpty)) {
    final key = row.first;
    if (chunkKey.firstMatch(key) case final match?) {
      final data = chunks.putIfAbsent(match[1]!, () => []);
      data.add((int.tryParse(match[2]!) ?? -1, row.sublist(1)));
    } else {
      if (headers.containsKey(key) && key.isNotEmpty) {
        throw const FormatException('STD 파일에 중복된 필드가 있습니다.');
      }
      headers[key] = row;
    }
  }

  String? value(String key) {
    final row = headers[key];
    return row?.length == 2 ? row![1] : null;
  }

  if (value('File-Spec') != '17' ||
      value('FileType') != 'Trace Data File' ||
      value('MeasureAxisNum') != '1') {
    throw const FormatException(
      'STD는 File-Spec 17 단일 축 Trace Data File을 지원합니다.',
    );
  }
  final baseCycle = int.tryParse(value('SamplingCycle') ?? '');
  final multiplier = int.tryParse(value('SettingCycle') ?? '');
  final count = int.tryParse(value('DataSize') ?? '');
  if (baseCycle == null ||
      baseCycle <= 0 ||
      baseCycle > 1000000 ||
      multiplier == null ||
      multiplier <= 0 ||
      multiplier > 65535 ||
      count == null ||
      count < 8 ||
      count > 262144) {
    throw const FormatException('STD 파일의 샘플 주기 또는 샘플 수가 유효하지 않습니다.');
  }

  final channels = <String, List<double>>{};
  for (final prefix in ['DataTrace', 'I/Otrace']) {
    for (var channel = 1; channel <= 4; channel++) {
      final key = '$prefix$channel';
      final samples = int.tryParse(value('$key-TraceSize') ?? '');
      final blocks = chunks[key];
      if ((samples == null || samples == 0) && blocks == null) continue;
      final info = headers[key];
      if (samples != count ||
          blocks == null ||
          info == null ||
          info.length < 7) {
        throw FormatException('STD 채널 $key의 메타데이터 또는 샘플 수가 다릅니다.');
      }
      final label = _channelLabel(
        info[6].trim().isEmpty ? key : '${info[6].trim()} · $key',
        info.length >= 8 ? info[7] : '',
      );
      final values = <double>[];
      for (final (position, (number, block)) in blocks.indexed) {
        if (position != number || block.isEmpty) {
          throw FormatException('STD 채널 $key의 샘플 블록 순서가 다릅니다.');
        }
        for (final cell in block) {
          final sample = double.tryParse(cell);
          if (sample == null || !sample.isFinite) {
            throw FormatException('STD 채널 $key에서 숫자 샘플을 읽을 수 없습니다.');
          }
          values.add(sample);
        }
      }
      if (values.length != count) {
        throw FormatException('STD 채널 $key의 선언된 샘플 수와 실제 샘플 수가 다릅니다.');
      }
      channels[label] = List.unmodifiable(values);
    }
  }

  if (channels.isEmpty) throw const FormatException('STD에서 기록된 채널이 없습니다.');
  // File-Spec 17: paired graph CSV timestamps confirm base µs × cycle multiplier.
  final interval = baseCycle * multiplier / 1000000;
  return TraceRecording(
    List<double>.unmodifiable([for (var i = 0; i < count; i++) i * interval]),
    Map.unmodifiable(channels),
    1 / interval,
  );
}

String _channelLabel(String name, String unit) {
  final suffix = unit.trim();
  return suffix.isEmpty || suffix == '-' ? name : '$name $suffix';
}
