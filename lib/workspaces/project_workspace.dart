import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../engineering/parameter_file.dart';
import '../engineering/parameter_project.dart';
import '../engineering/parameter_spec.dart';
import '../sigma_csv.dart';
import '../studio_files.dart';
import 'parameter_edit_dialog.dart';

class ProjectWorkspace extends StatefulWidget {
  const ProjectWorkspace({
    super.key,
    required this.activeSnapshot,
    this.onOpenSnapshot,
  });

  final ParameterSnapshot? activeSnapshot;
  final void Function(ParameterSnapshot snapshot, int axis)? onOpenSnapshot;

  @override
  State<ProjectWorkspace> createState() => ProjectWorkspaceState();
}

class ProjectWorkspaceState extends State<ProjectWorkspace> {
  final _name = TextEditingController(text: '새 프로젝트');
  ParameterSnapshot? _baseline;
  ParameterSnapshot? _candidate;
  int _baselineAxis = 0;
  int _candidateAxis = 0;
  bool _busy = false;
  String? _message;
  String? _comparisonError;
  List<ParameterDifference> _differences = const [];

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _setSnapshot(ParameterSnapshot snapshot, bool baseline) {
    if (baseline) {
      _baseline = snapshot;
      _baselineAxis = 0;
    } else {
      _candidate = snapshot;
      _candidateAxis = 0;
    }
    _compare();
  }

  void stageEditorSnapshots(
    ParameterSnapshot baseline,
    ParameterSnapshot candidate,
    int axis,
  ) {
    setState(() {
      _baseline = baseline;
      _candidate = candidate;
      _baselineAxis = _candidateAxis = axis;
      _compare();
    });
  }

  void _compare() {
    _comparisonError = null;
    _differences = const [];
    final baseline = _baseline;
    final candidate = _candidate;
    if (baseline == null || candidate == null) return;
    try {
      _differences = compareParameterAxes(
        baseline.catalog,
        _baselineAxis,
        candidate.catalog,
        _candidateAxis,
      );
    } on FormatException catch (error) {
      _comparisonError = error.message;
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await action();
    } on FormatException catch (error) {
      if (mounted) setState(() => _message = error.message);
    } catch (_) {
      if (mounted) setState(() => _message = '파일 작업을 완료하지 못했습니다.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadSnapshot(bool baseline) async => _run(() async {
    final file = await openFile(acceptedTypeGroups: parameterFileTypes);
    if (file == null) return;
    final catalog = await compute(parseParameterFile, (
      name: file.name,
      bytes: await file.readAsBytes(),
    ));
    if (mounted) {
      setState(
        () => _setSnapshot(ParameterSnapshot(file.name, catalog), baseline),
      );
    }
  });

  Future<void> openProject() async => _run(() async {
    final file = await openFile(acceptedTypeGroups: const [projectFiles]);
    if (file == null) return;
    final project = await compute(
      ParameterProject.decode,
      await file.readAsString(),
    );
    if (!mounted) return;
    setState(() {
      _name.text = project.name;
      _baseline = project.baseline;
      _candidate = project.candidate;
      _baselineAxis = project.baselineAxis;
      _candidateAxis = project.candidateAxis;
      _compare();
    });
  });

  Future<void> saveProject() async => _run(() async {
    final baseline = _baseline;
    final name = _name.text.trim();
    if (baseline == null || name.isEmpty) {
      throw const FormatException('프로젝트 이름과 기준 CSV를 지정하세요.');
    }
    final project = ParameterProject(
      name: name,
      baseline: baseline,
      candidate: _candidate,
      baselineAxis: _baselineAxis,
      candidateAxis: _candidateAxis,
    );
    await _writeDocument(
      type: projectFiles,
      name: 'servo-project.json',
      contents: await compute(_encodeProject, project),
      success: '프로젝트를 저장했습니다.',
    );
  });

  Future<void> _editCandidate(
    ParameterSnapshot source,
    int axis,
    List<EditableParameter> entries,
  ) async {
    final edit = await showDialog<OfflineParameterEdit>(
      context: context,
      builder: (context) => ParameterEditDialog(
        entries: entries,
        axis: source.catalog.axes[axis],
        axisIndex: axis,
      ),
    );
    if (!mounted || edit == null) return;
    final catalog = editOfflineParameter(
      source.catalog,
      axis,
      edit.row,
      edit.raw,
    );
    setState(() {
      _candidate = ParameterSnapshot(
        _candidate == null ? '${source.source} (편집본)' : source.source,
        catalog,
      );
      _candidateAxis = axis;
      _compare();
    });
  }

  Future<void> _exportCsv(ParameterSnapshot snapshot) => _run(() async {
    await _writeDocument(
      type: csvFiles,
      name: 'parameters.csv',
      contents: await compute(_encodeCsv, snapshot),
      success: 'CSV를 저장했습니다.',
    );
  });

  Future<void> _writeDocument({
    required XTypeGroup type,
    required String name,
    required String contents,
    required String success,
  }) async {
    final target = await getSaveLocation(
      acceptedTypeGroups: [type],
      suggestedName: name,
    );
    if (target == null) return;
    await XFile.fromData(utf8.encode(contents)).saveTo(target.path);
    if (mounted) setState(() => _message = success);
  }

  @override
  Widget build(BuildContext context) {
    final desktopSave = supportsDesktopSave;
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
          sliver: SliverList.list(
            children: [
              Text(
                '프로젝트 · 축 비교',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 250,
                    child: TextField(
                      controller: _name,
                      decoration: const InputDecoration(labelText: '프로젝트 이름'),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : openProject,
                    icon: const Icon(Icons.folder_open_outlined),
                    label: const Text('프로젝트 열기'),
                  ),
                  if (desktopSave)
                    FilledButton.icon(
                      onPressed: _busy || _baseline == null
                          ? null
                          : saveProject,
                      icon: const Icon(Icons.save_outlined),
                      label: const Text('프로젝트 저장'),
                    ),
                ],
              ),
              if (!desktopSave)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('프로젝트 파일 저장은 데스크톱에서 사용할 수 있습니다.'),
                ),
              const SizedBox(height: 12),
              _snapshotCard(baseline: true, canExport: desktopSave),
              const SizedBox(height: 8),
              _snapshotCard(baseline: false, canExport: desktopSave),
              if (_busy) const LinearProgressIndicator(),
              if (_message case final message?) Text(message),
              const SizedBox(height: 14),
              if (_comparisonError case final error?)
                Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                )
              else if (_baseline != null && _candidate != null)
                Text(
                  _differences.isEmpty
                      ? '차이가 없습니다'
                      : '차이 ${_differences.length}개',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
            ],
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          sliver: SliverList.builder(
            itemCount: _differences.length,
            itemBuilder: (context, index) =>
                _differenceTile(_differences[index]),
          ),
        ),
      ],
    );
  }

  Widget _snapshotCard({required bool baseline, required bool canExport}) {
    final snapshot = baseline ? _baseline : _candidate;
    final activeSnapshot = widget.activeSnapshot;
    final editSource = baseline ? null : _candidate ?? _baseline;
    final editAxis = _candidate == null ? _baselineAxis : _candidateAxis;
    final entries = editSource == null
        ? const <EditableParameter>[]
        : editableParameters(editSource.catalog, editAxis);
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(baseline ? '기준 스냅샷' : '비교 스냅샷'),
            const SizedBox(height: 6),
            if (snapshot != null) ...[
              Text(snapshot.source, overflow: TextOverflow.ellipsis),
              DropdownButton<int>(
                isExpanded: true,
                value: baseline ? _baselineAxis : _candidateAxis,
                items: [
                  for (final (index, axis) in snapshot.catalog.axes.indexed)
                    DropdownMenuItem(
                      value: index,
                      child: Text(
                        '${axis.model} · ${axis.name}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: _busy
                    ? null
                    : (index) {
                        if (index == null) return;
                        setState(() {
                          if (baseline) {
                            _baselineAxis = index;
                          } else {
                            _candidateAxis = index;
                          }
                          _compare();
                        });
                      },
              ),
            ],
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: _busy ? null : () => _loadSnapshot(baseline),
                  child: const Text('CSV / USR / USRS 선택'),
                ),
                TextButton(
                  onPressed: _busy || activeSnapshot == null
                      ? null
                      : () => setState(
                          () => _setSnapshot(activeSnapshot, baseline),
                        ),
                  child: const Text('현재 파라미터 사용'),
                ),
                if (!baseline && editSource != null)
                  TextButton(
                    onPressed: _busy || entries.isEmpty
                        ? null
                        : () => _editCandidate(editSource, editAxis, entries),
                    child: const Text('비교값 편집'),
                  ),
                if (snapshot != null && widget.onOpenSnapshot != null)
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => widget.onOpenSnapshot!(
                            snapshot,
                            baseline ? _baselineAxis : _candidateAxis,
                          ),
                    child: const Text('Open in Edit Parameters'),
                  ),
                if (canExport && snapshot != null)
                  TextButton(
                    onPressed: _busy ? null : () => _exportCsv(snapshot),
                    child: const Text('CSV 내보내기'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _differenceTile(ParameterDifference difference) {
    final type = switch (difference.kind) {
      ParameterDifferenceKind.value => '원본값 변경',
      ParameterDifferenceKind.metadata => '메타데이터 변경',
      ParameterDifferenceKind.added => '추가',
      ParameterDifferenceKind.removed => '누락',
    };
    String cell(SigmaParameter? row, SigmaValue? value) {
      if (row == null || value == null) return '—';
      final raw = value.csvText.isEmpty ? '빈 셀' : value.csvText;
      final register = value.register;
      final contents = register == null
          ? raw
          : [
              raw,
              if (register.sizeBytes case final size?) '$size B',
              if (register.btoFlag case final flag?) 'BTO $flag',
            ].join(' · ');
      if (difference.kind != ParameterDifferenceKind.metadata) return contents;
      return '${row.name} · ${row.unit.isEmpty ? '단위 미지정' : row.unit}'
          '${row.marker.isEmpty ? '' : ' · ${row.marker}'} · $contents';
    }

    return Card.outlined(
      child: ListTile(
        title: Text(
          '${difference.parameter.number} · ${difference.parameter.name}',
        ),
        subtitle: Text(
          '$type\n기준  ${cell(difference.baseline, difference.before)}\n비교  ${cell(difference.candidate, difference.after)}',
        ),
      ),
    );
  }
}

String _encodeCsv(ParameterSnapshot snapshot) => snapshot.toCsv();

String _encodeProject(ParameterProject project) => project.encode();
