import 'dart:convert';

import 'package:csv/csv.dart';

import '../sigma_csv.dart';

class ParameterSnapshot {
  const ParameterSnapshot(this.source, this.catalog);

  final String source;
  final SigmaCatalog catalog;

  String toCsv() => csv.encode([
    [' ', 'No.', 'Name', 'Unit', for (final axis in catalog.axes) axis.model],
    [' ', 'No.', 'Name', 'Unit', for (final axis in catalog.axes) axis.name],
    for (final p in catalog.parameters)
      [p.marker, p.number, p.name, p.unit, for (final v in p.values) v.csvText],
  ]);
}

class ParameterProject {
  const ParameterProject({
    required this.name,
    required this.baseline,
    this.candidate,
    this.baselineAxis = 0,
    this.candidateAxis = 0,
  });

  final String name;
  final ParameterSnapshot baseline;
  final ParameterSnapshot? candidate;
  final int baselineAxis;
  final int candidateAxis;

  String encode() {
    Map<String, Object> encodeSnapshot(ParameterSnapshot snapshot) {
      final registers = <List<int?>>[
        for (final (row, parameter) in snapshot.catalog.parameters.indexed)
          for (final (axis, value) in parameter.values.indexed)
            if (value.isMissing)
              [row, axis]
            else if (value.register case final info?)
              [row, axis, info.sizeBytes, info.btoFlag],
      ];
      return {
        'source': snapshot.source,
        'csv': snapshot.toCsv(),
        if (registers.isNotEmpty) 'backupRegisters': registers,
      };
    }

    return jsonEncode({
      'format': 'ai-servo-studio',
      'version': 1,
      'name': name,
      'baseline': encodeSnapshot(baseline),
      'baselineAxis': baselineAxis,
      if (candidate case final snapshot?) ...{
        'candidate': encodeSnapshot(snapshot),
        'candidateAxis': candidateAxis,
      },
    });
  }

  static ParameterProject decode(String contents) {
    final data = jsonDecode(contents);
    if (data is! Map<String, dynamic> ||
        data['format'] != 'ai-servo-studio' ||
        data['version'] is! int ||
        data['version'] != 1) {
      throw const FormatException('지원하는 AI Servo Studio 프로젝트 형식은 버전 1입니다.');
    }
    final name = data['name'];
    if (name is! String || name.trim().isEmpty) {
      throw const FormatException('프로젝트 이름이 비어 있습니다.');
    }
    final baseline = _decodeSnapshot(data['baseline']);
    final candidate = data.containsKey('candidate')
        ? _decodeSnapshot(data['candidate'])
        : null;
    return ParameterProject(
      name: name,
      baseline: baseline,
      candidate: candidate,
      baselineAxis: _decodeAxis(data['baselineAxis'], baseline),
      candidateAxis: candidate == null
          ? 0
          : _decodeAxis(data['candidateAxis'], candidate),
    );
  }

  static int _decodeAxis(Object? value, ParameterSnapshot snapshot) {
    if (value is int && value >= 0 && value < snapshot.catalog.axes.length) {
      return value;
    }
    throw const FormatException('프로젝트의 축 번호가 범위를 벗어났습니다.');
  }

  static ParameterSnapshot _decodeSnapshot(Object? data) {
    if (data case {'source': final String source, 'csv': final String csvText}
        when source.trim().isNotEmpty) {
      final catalog = parseSigmaCsv(utf8.encode(csvText));
      final info = (data as Map)['backupRegisters'];
      if (info == null) return ParameterSnapshot(source, catalog);
      return ParameterSnapshot(source, _restoreRegisters(catalog, info));
    }
    throw const FormatException('프로젝트에서 CSV 스냅샷을 읽을 수 없습니다.');
  }

  static SigmaCatalog _restoreRegisters(SigmaCatalog catalog, Object fields) {
    const invalid = FormatException('프로젝트의 백업 레지스터 메타데이터가 유효하지 않습니다.');
    if (fields is! List) throw invalid;
    final rows = <int, List<SigmaValue>>{};
    final seen = <(int, int)>{};
    for (final field in fields) {
      if (field case [int row, int axis]
          when row >= 0 &&
              row < catalog.parameters.length &&
              axis >= 0 &&
              axis < catalog.axes.length &&
              catalog.parameters[row].values[axis].csvText.isEmpty &&
              seen.add((row, axis))) {
        final values = rows.putIfAbsent(
          row,
          () => [...catalog.parameters[row].values],
        );
        values[axis] = SigmaValue.missing();
        continue;
      }
      if (field case [int row, int axis, final size, final flag]
          when row >= 0 &&
              row < catalog.parameters.length &&
              axis >= 0 &&
              axis < catalog.axes.length &&
              (size == null ||
                  (size is int && const {1, 2, 4}.contains(size))) &&
              (flag == null || (flag is int && const {0, 1}.contains(flag))) &&
              (size != null || flag == null) &&
              catalog.parameters[row].values[axis].csvText.isNotEmpty &&
              seen.add((row, axis))) {
        final values = rows.putIfAbsent(
          row,
          () => [...catalog.parameters[row].values],
        );
        values[axis] = SigmaValue.fromCell(
          values[axis].csvText,
          register: (sizeBytes: size as int?, btoFlag: flag as int?),
        );
      } else {
        throw invalid;
      }
    }
    return SigmaCatalog(
      axes: catalog.axes,
      parameters: [
        for (final (row, parameter) in catalog.parameters.indexed)
          if (rows[row] case final values?)
            parameter.withValues([
              for (final value in values)
                if (value.register == null && value.csvText.isEmpty)
                  SigmaValue.missing()
                else
                  value,
            ])
          else
            parameter,
      ],
    );
  }
}

enum ParameterDifferenceKind { value, metadata, added, removed }

class ParameterDifference {
  const ParameterDifference({
    required this.kind,
    this.baseline,
    this.candidate,
    this.before,
    this.after,
  });

  final ParameterDifferenceKind kind;
  final SigmaParameter? baseline;
  final SigmaParameter? candidate;
  SigmaParameter get parameter => candidate ?? baseline!;
  final SigmaValue? before;
  final SigmaValue? after;
}

List<ParameterDifference> compareParameterAxes(
  SigmaCatalog baseline,
  int baselineAxis,
  SigmaCatalog candidate,
  int candidateAxis,
) {
  String partNumber(SigmaAxis axis) =>
      axis.model.replaceFirst(RegExp(r'^\d+-'), '').toUpperCase();
  if (partNumber(baseline.axes[baselineAxis]) !=
      partNumber(candidate.axes[candidateAxis])) {
    throw const FormatException('비교하려면 동일한 모델의 축을 선택하세요.');
  }

  Map<String, SigmaParameter> index(SigmaCatalog catalog, int axis) {
    final result = <String, SigmaParameter>{};
    for (final parameter in catalog.parameters) {
      if (parameter.values[axis].isMissing) continue;
      final key = parameter.number.toUpperCase();
      if (result.containsKey(key)) {
        throw FormatException('${parameter.number} 번호가 두 번 이상 있어 비교할 수 없습니다.');
      }
      result[key] = parameter;
    }
    return result;
  }

  final old = index(baseline, baselineAxis);
  final next = index(candidate, candidateAxis);
  final differences = <ParameterDifference>[];
  for (final key in {...old.keys, ...next.keys}) {
    final before = old[key];
    final after = next[key];
    final oldValue = before?.values[baselineAxis];
    final newValue = after?.values[candidateAxis];
    final kind = switch ((before, after)) {
      (null, _) => ParameterDifferenceKind.added,
      (_, null) => ParameterDifferenceKind.removed,
      (final p?, final q?)
          when p.unit != q.unit || p.name != q.name || p.marker != q.marker =>
        ParameterDifferenceKind.metadata,
      _ when oldValue!.raw != newValue!.raw => ParameterDifferenceKind.value,
      _
          when oldValue.csvText != newValue.csvText ||
              oldValue.register != newValue.register =>
        ParameterDifferenceKind.metadata,
      _ => null,
    };
    if (kind != null) {
      differences.add(
        ParameterDifference(
          kind: kind,
          baseline: before,
          candidate: after,
          before: oldValue,
          after: newValue,
        ),
      );
    }
  }
  return differences;
}
