import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'engineering/parameter_project.dart';
import 'engineering/parameter_spec.dart';
import 'sigma_csv.dart';
import 'studio_files.dart';
import 'workspaces/analysis_workspaces.dart';
import 'workspaces/project_workspace.dart';

void main() => runApp(const ServoStudioApp());

const _blue = Color(0xFF215AC8);
const _ink = Color(0xFF19263A);
const _muted = Color(0xFF506078);
const _line = Color(0xFFDCE3ED);
const _panel = Color(0xFFF5F7FB);
const _selection = Color(0xFFE9F0FF);
const _mono = 'Menlo';

class ServoStudioApp extends StatelessWidget {
  const ServoStudioApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AI Servo Studio',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: _blue),
        scaffoldBackgroundColor: Colors.white,
        dividerColor: _line,
        splashFactory: InkRipple.splashFactory,
        inputDecorationTheme: const InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          isDense: true,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(8)),
            borderSide: BorderSide(color: _line),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(8)),
            borderSide: BorderSide(color: _line),
          ),
        ),
      ),
      home: const _StudioShell(),
    );
  }
}

enum _ValueFilter {
  all('모든 값'),
  described('설명 있는 값'),
  bare('설명 없는 값');

  const _ValueFilter(this.label);

  final String label;

  bool matches(SigmaValue value) => switch (this) {
    all => true,
    described => value.hasDescription,
    bare => !value.hasDescription,
  };
}

class _StudioShell extends StatefulWidget {
  const _StudioShell();

  @override
  State<_StudioShell> createState() => _StudioShellState();
}

class _StudioShellState extends State<_StudioShell> {
  int _tab = 0;
  ParameterSnapshot? _snapshot;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        children: [
          DefaultTabController(
            length: 4,
            child: TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              onTap: (index) => setState(() => _tab = index),
              tabs: const [
                Tab(text: '파라미터'),
                Tab(text: '프로젝트'),
                Tab(text: '트레이스'),
                Tab(text: '시뮬레이션'),
              ],
            ),
          ),
          Expanded(
            child: IndexedStack(
              index: _tab,
              children: [
                ExcludeFocus(
                  excluding: _tab != 0,
                  child: _Workspace(
                    onSnapshot: (snapshot) =>
                        setState(() => _snapshot = snapshot),
                  ),
                ),
                ExcludeFocus(
                  excluding: _tab != 1,
                  child: ProjectWorkspace(activeSnapshot: _snapshot),
                ),
                const TraceWorkspace(),
                const SimulationWorkspace(),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _Workspace extends StatefulWidget {
  const _Workspace({required this.onSnapshot});

  final ValueChanged<ParameterSnapshot> onSnapshot;

  @override
  State<_Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<_Workspace> {
  final _query = TextEditingController();
  final _searchFocus = FocusNode();
  final _listScroll = ScrollController();
  SigmaCatalog? _catalog;
  SigmaParameter? _selected;
  String? _source;
  String? _error;
  String? _group;
  var _valueFilter = _ValueFilter.all;
  var _axisIndex = 0;
  var _busy = true;
  var _checkedBundledCsv = false;
  var _showNarrowDetail = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_checkedBundledCsv) return;
    _checkedBundledCsv = true;
    _loadBundledCsv(DefaultAssetBundle.of(context));
  }

  @override
  void dispose() {
    _query.dispose();
    _searchFocus.dispose();
    _listScroll.dispose();
    super.dispose();
  }

  Future<void> _loadBundledCsv(AssetBundle bundle) async {
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(bundle);
      if (!manifest.listAssets().contains(sigmaAssetPath)) return;
      final bytes = await bundle.load(sigmaAssetPath);
      await _load('SigmaX_Parameters.csv', Uint8List.sublistView(bytes));
    } catch (error) {
      _showError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openCsv() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final file = await openFile(acceptedTypeGroups: const [csvFiles]);
      if (file != null) await _load(file.name, await file.readAsBytes());
    } catch (error) {
      _showError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _load(String name, Uint8List bytes) async {
    final catalog = await compute(parseSigmaCsv, bytes);
    if (!mounted) return;
    _query.clear();
    _scrollToTop();
    setState(() {
      _catalog = catalog;
      _source = name;
      _error = null;
      _group = null;
      _axisIndex = 0;
      _selected = null;
      _showNarrowDetail = false;
      _valueFilter = _ValueFilter.all;
    });
    widget.onSnapshot(ParameterSnapshot(name, catalog));
  }

  void _showError(Object error) {
    if (!mounted) return;
    setState(() {
      _error = error is FormatException
          ? error.message
          : 'CSV를 열 수 없습니다. 파일 위치와 읽기 권한을 확인하세요.';
    });
  }

  void _scrollToTop() {
    if (_listScroll.hasClients) _listScroll.jumpTo(0);
  }

  void _updateFilters(VoidCallback update) {
    _scrollToTop();
    setState(update);
  }

  void _focusSearch() {
    if (_catalog == null) return;
    if (_showNarrowDetail) {
      setState(() => _showNarrowDetail = false);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _searchFocus.requestFocus();
      });
    } else {
      _searchFocus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final catalog = _catalog;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyO, meta: true): _openCsv,
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
            _focusSearch,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                _toolbar(),
                if (_busy) const LinearProgressIndicator(minHeight: 2),
                if (_error case final error?)
                  Material(
                    color: const Color(0xFFFFF2E7),
                    child: ListTile(
                      dense: true,
                      leading: const Icon(Icons.error_outline),
                      title: Text(error),
                      trailing: IconButton(
                        tooltip: '오류 메시지 닫기',
                        onPressed: () => setState(() => _error = null),
                        icon: const Icon(Icons.close),
                      ),
                    ),
                  ),
                Expanded(
                  child: catalog == null ? _emptyWorkspace() : _browse(catalog),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _toolbar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: _line)),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _blue,
              borderRadius: BorderRadius.circular(11),
            ),
            child: const Text(
              'Σ',
              style: TextStyle(
                color: Colors.white,
                fontSize: 26,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'AI Servo Studio',
                  style: TextStyle(
                    color: _ink,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text('Σ-X 파라미터', style: TextStyle(color: _muted)),
              ],
            ),
          ),
          FilledButton.icon(
            onPressed: _busy ? null : _openCsv,
            icon: const Icon(Icons.file_open_outlined, size: 18),
            label: const Text('CSV 열기'),
            style: FilledButton.styleFrom(
              backgroundColor: _blue,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyWorkspace() {
    if (_busy) return const Center(child: Text('CSV 읽는 중…'));
    return const ColoredBox(
      color: _panel,
      child: _EmptyMessage(
        icon: Icons.description_outlined,
        title: '파라미터 CSV를 열어 주세요',
        text: 'CSV 열기를 눌러 SigmaWin+에서 내보낸 파일을 선택하세요.',
      ),
    );
  }

  Widget _browse(SigmaCatalog catalog) {
    final terms = _query.text
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((term) => term.isNotEmpty)
        .toList();
    final groups =
        catalog.parameters.map((parameter) => parameter.group).toSet().toList()
          ..sort();
    final visible = catalog.parameters.where((parameter) {
      return (_group == null || parameter.group == _group) &&
          _valueFilter.matches(parameter.values[_axisIndex]) &&
          terms.every(
            (term) =>
                parameter.searchText.contains(term) ||
                parameter.values[_axisIndex].searchText.contains(term),
          );
    }).toList();
    final selected = visible.contains(_selected)
        ? _selected
        : visible.firstOrNull;
    final axis = catalog.axes[_axisIndex];

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 920;
        if (!wide && _showNarrowDetail && selected != null) {
          return _ParameterDetails(
            parameter: selected,
            axis: axis,
            value: selected.values[_axisIndex],
            onBack: () => setState(() => _showNarrowDetail = false),
          );
        }
        final results = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _filters(catalog, axis, groups, visible.length),
            Expanded(child: _results(visible, wide ? selected : null)),
          ],
        );
        if (!wide) return results;

        return Row(
          children: [
            Expanded(flex: 3, child: results),
            const VerticalDivider(width: 1, thickness: 1),
            Expanded(
              flex: 2,
              child: selected == null
                  ? const ColoredBox(
                      color: _panel,
                      child: _EmptyMessage(
                        icon: Icons.article_outlined,
                        title: '파라미터 상세',
                      ),
                    )
                  : _ParameterDetails(
                      parameter: selected,
                      axis: axis,
                      value: selected.values[_axisIndex],
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _filters(
    SigmaCatalog catalog,
    SigmaAxis axis,
    List<String> groups,
    int count,
  ) {
    return ColoredBox(
      color: _panel,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 17, 20, 13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.description_outlined, size: 17, color: _muted),
                const SizedBox(width: 7),
                Expanded(
                  child: Tooltip(
                    message: _source!,
                    child: Text(
                      _source!,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: _ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '$count / ${catalog.parameters.length}개',
                  style: const TextStyle(
                    color: _muted,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              '${axis.model}  ·  ${axis.name}',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: _muted,
                fontSize: 12,
                fontFamily: _mono,
              ),
            ),
            const SizedBox(height: 13),
            TextField(
              controller: _query,
              focusNode: _searchFocus,
              onChanged: (_) => _updateFilters(() {}),
              decoration: InputDecoration(
                hintText: '번호, 이름, 단위 또는 값 검색',
                prefixIcon: const Icon(Icons.search, size: 21),
                suffixIcon: _query.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: '검색어 지우기',
                        onPressed: () => _updateFilters(_query.clear),
                        icon: const Icon(Icons.close, size: 18),
                      ),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 7,
              children: [
                _filterMenu<String>(
                  tooltip: '파라미터 그룹',
                  label: _group ?? '모든 그룹',
                  icon: Icons.filter_list,
                  choices: [for (final group in groups) (group, group)],
                  resetLabel: '모든 그룹',
                  onSelected: (value) => _updateFilters(() => _group = value),
                ),
                _filterMenu<_ValueFilter>(
                  tooltip: '값 형식',
                  label: _valueFilter.label,
                  icon: Icons.tune,
                  choices: [
                    for (final filter in _ValueFilter.values)
                      (filter, filter.label),
                  ],
                  onSelected: (value) =>
                      _updateFilters(() => _valueFilter = value!),
                ),
                if (catalog.axes.length > 1)
                  _filterMenu<int>(
                    tooltip: '모델 및 축',
                    label: axis.name,
                    icon: Icons.swap_horiz,
                    choices: [
                      for (final (index, axis) in catalog.axes.indexed)
                        (index, '${axis.model} · ${axis.name}'),
                    ],
                    onSelected: (value) =>
                        _updateFilters(() => _axisIndex = value!),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _filterMenu<T>({
    required String tooltip,
    required String label,
    required IconData icon,
    required List<(T, String)> choices,
    required ValueChanged<T?> onSelected,
    String? resetLabel,
  }) {
    return Tooltip(
      message: tooltip,
      child: MenuAnchor(
        menuChildren: [
          if (resetLabel != null)
            MenuItemButton(
              onPressed: () => onSelected(null),
              child: Text(resetLabel),
            ),
          for (final (value, title) in choices)
            MenuItemButton(
              onPressed: () => onSelected(value),
              child: Text(title),
            ),
        ],
        builder: (context, controller, child) => OutlinedButton.icon(
          onPressed: () {
            if (controller.isOpen) {
              controller.close();
            } else {
              controller.open();
            }
          },
          icon: Icon(icon, size: 17),
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label),
              const SizedBox(width: 4),
              const Icon(Icons.expand_more, size: 16),
            ],
          ),
          style: OutlinedButton.styleFrom(
            foregroundColor: _ink,
            backgroundColor: Colors.white,
            side: const BorderSide(color: _line),
            minimumSize: const Size(0, 34),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(7),
            ),
            visualDensity: VisualDensity.compact,
          ),
        ),
      ),
    );
  }

  Widget _results(List<SigmaParameter> visible, SigmaParameter? selected) {
    return Column(
      children: [
        Container(
          decoration: const BoxDecoration(
            color: Color(0xFFEEF2F8),
            border: Border.symmetric(horizontal: BorderSide(color: _line)),
          ),
          child: const _TableCells(
            number: Text('번호'),
            name: Text('파라미터 이름'),
            value: Text('원본값'),
            style: TextStyle(
              color: _muted,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Expanded(
          child: visible.isEmpty
              ? const _EmptyMessage(
                  icon: Icons.search_off,
                  title: '검색 결과가 없습니다',
                  text: '검색어나 필터를 바꿔 보세요.',
                )
              : ListView.builder(
                  controller: _listScroll,
                  itemCount: visible.length,
                  itemExtent: 45,
                  itemBuilder: (context, index) {
                    final parameter = visible[index];
                    final value = parameter.values[_axisIndex];
                    final active = identical(parameter, selected);
                    final rowColor = active
                        ? _selection
                        : index.isEven
                        ? Colors.white
                        : const Color(0xFFFAFBFD);
                    return Semantics(
                      selected: active,
                      child: Material(
                        color: rowColor,
                        child: InkWell(
                          onTap: () => setState(() {
                            _selected = parameter;
                            _showNarrowDetail = true;
                          }),
                          child: _TableCells(
                            number: Text(
                              parameter.number,
                              style: TextStyle(
                                fontFamily: _mono,
                                color: active ? _blue : _ink,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            name: Text(parameter.name),
                            value: Text(
                              _orMissing(value.raw),
                              style: const TextStyle(fontFamily: _mono),
                            ),
                            style: const TextStyle(color: _ink, fontSize: 13),
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

String _orMissing(String value) => value.isEmpty ? '—' : value;

class _TableCells extends StatelessWidget {
  const _TableCells({
    required this.number,
    required this.name,
    required this.value,
    required this.style,
  });

  final Text number;
  final Text name;
  final Text value;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: DefaultTextStyle(
        style: style,
        overflow: TextOverflow.ellipsis,
        maxLines: 1,
        child: Row(
          children: [
            SizedBox(width: 133, child: number),
            Expanded(child: name),
            const SizedBox(width: 12),
            SizedBox(width: 99, child: value),
          ],
        ),
      ),
    );
  }
}

class _ParameterDetails extends StatelessWidget {
  const _ParameterDetails({
    required this.parameter,
    required this.axis,
    required this.value,
    this.onBack,
  });

  final SigmaParameter parameter;
  final SigmaAxis axis;
  final SigmaValue value;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final spec = findParameterSpec(axis, parameter);
    final numeric = value.hasDescription ? null : spec?.readRaw(value.raw);
    return ColoredBox(
      color: _panel,
      child: SelectionArea(
        child: ListView(
          key: ObjectKey(parameter),
          padding: const EdgeInsets.all(24),
          children: [
            if (onBack != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: onBack,
                  icon: const Icon(Icons.arrow_back, size: 18),
                  label: const Text('목록으로'),
                ),
              ),
            Text(
              parameter.number,
              style: const TextStyle(
                color: _blue,
                fontFamily: _mono,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              parameter.name,
              style: const TextStyle(
                color: _ink,
                fontSize: 24,
                height: 1.2,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              '${axis.model}  ·  ${axis.name}',
              style: const TextStyle(color: _muted),
            ),
            const SizedBox(height: 5),
            Text(
              '${parameter.group}  ·  단위 ${_orMissing(parameter.unit)}',
              style: const TextStyle(color: _muted),
            ),
            if (parameter.marker.isNotEmpty) Text('표시 ${parameter.marker}'),
            const SizedBox(height: 22),
            _ValueCard(label: '원본값', text: value.raw, monospace: true),
            const SizedBox(height: 10),
            _ValueCard(label: '표시값', text: value.display),
            const SizedBox(height: 10),
            _ValueCard(label: 'CSV 셀', text: value.csvText),
            if (spec != null) ...[
              const SizedBox(height: 10),
              _ValueCard(
                label: '공식 사양',
                text: [
                  if (numeric != null) '환산값 ${spec.toPhysical(numeric)}',
                  '원본 범위 ${spec.minRaw}~${spec.maxRaw}',
                  '문서 기본값 ${spec.defaultRaw} (${spec.toPhysical(spec.defaultRaw)})',
                  parameterSpecSource,
                ].join('\n'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ValueCard extends StatelessWidget {
  const _ValueCard({
    required this.label,
    required this.text,
    this.monospace = false,
  });

  final String label;
  final String text;
  final bool monospace;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: _line),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(
                color: _muted,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              _orMissing(text),
              style: TextStyle(
                color: _ink,
                height: 1.38,
                fontSize: 14,
                fontFamily: monospace ? _mono : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyMessage extends StatelessWidget {
  const _EmptyMessage({required this.icon, required this.title, this.text});

  final IconData icon;
  final String title;
  final String? text;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 34, color: _muted),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: _ink,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (text != null) ...[
              const SizedBox(height: 7),
              Text(
                text!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: _muted),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
