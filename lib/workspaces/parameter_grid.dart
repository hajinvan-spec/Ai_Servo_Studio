import 'dart:convert';
import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../engineering/parameter_project.dart';
import '../engineering/parameter_spec.dart';
import '../sigma_csv.dart';
import '../online/sigma_usb_data.dart';
import '../studio_files.dart';
import 'sigmawin_shell.dart';

typedef StageParameters = void Function(
  ParameterSnapshot baseline,
  ParameterSnapshot candidate,
  int axis, {
  required bool save,
});

class ParameterGrid extends StatefulWidget {
  const ParameterGrid({
    super.key,
    required this.snapshot,
    required this.axis,
    required this.onAxis,
    required this.onImport,
    required this.onProjectOpen,
    required this.onStage,
    this.onReadUsb,
    this.onWriteUsb,
  });
  final ParameterSnapshot? snapshot;
  final int axis;
  final ValueChanged<int> onAxis;
  final VoidCallback? onImport;
  final VoidCallback onProjectOpen;
  final StageParameters onStage;
  final VoidCallback? onReadUsb;
  final Future<String?> Function(String number, int expected, int value)?
  onWriteUsb;

  @override
  State<ParameterGrid> createState() => _ParameterGridState();
}

class _ParameterGridState extends State<ParameterGrid> {
  final _search = TextEditingController();
  final _editor = TextEditingController();
  final _scroll = ScrollController();
  final _horizontal = ScrollController();
  final _searchFocus = FocusNode();
  String? _group;
  int? _selectedRow;
  (int, int)? _editing;
  SigmaCatalog? _edited;
  bool _descriptions = true;
  bool _hierarchy = false;
  bool _categoryVisible = true;
  bool _exporting = false;
  final _collapsed = <String>{};
  String? _message;

  SigmaCatalog? get _catalog => _edited ?? widget.snapshot?.catalog;

  @override
  void didUpdateWidget(covariant ParameterGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.axis != oldWidget.axis && _editing?.$2 != widget.axis) {
      _editing = null;
      _message = null;
    }
  }

  @override
  void dispose() {
    _search.dispose();
    _editor.dispose();
    _searchFocus.dispose();
    _scroll.dispose();
    _horizontal.dispose();
    super.dispose();
  }

  void _refilter(VoidCallback change) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _editing = null;
      _selectedRow = null;
      _message = null;
      change();
    });
  }

  ParameterSnapshot _workingSnapshot() => ParameterSnapshot(
    _edited == null
        ? widget.snapshot!.source
        : '${widget.snapshot!.source} (edited)',
    _catalog!,
  );

  void _stage({required bool save}) => widget.onStage(
    widget.snapshot!,
    _workingSnapshot(),
    widget.axis,
    save: save,
  );

  Future<void> _export() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final csv = _workingSnapshot().toCsv();
      final target = await getSaveLocation(
        acceptedTypeGroups: const [csvFiles],
        suggestedName: 'parameters.csv',
      );
      if (target == null) return;
      await XFile.fromData(utf8.encode(csv)).saveTo(target.path);
      if (mounted) setState(() => _message = 'CSV exported.');
    } catch (_) {
      if (mounted) setState(() => _message = 'Could not export the CSV.');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _select(int row, int axis) {
    widget.onAxis(axis);
    setState(() {
      _selectedRow = row;
      if (_editing != (row, axis)) {
        _editing = null;
        _message = null;
      }
    });
  }

  void _startEdit(int row, int axis) {
    _select(row, axis);
    final catalog = _catalog!;
    if (!editableParameters(catalog, axis).any((entry) => entry.row == row)) {
      setState(
        () => _message = 'This cell has no verified offline editing rule.',
      );
      return;
    }
    _editor.text = catalog.parameters[row].values[axis].raw;
    _editor.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _editor.text.length,
    );
    setState(() => _editing = (row, axis));
  }

  void _commit(int row, int axis, String value) {
    try {
      final edited = editOfflineParameter(_catalog!, axis, row, value);
      setState(() {
        _edited = edited;
        _editing = null;
        _message = null;
      });
    } on FormatException catch (error) {
      setState(() => _message = error.message);
    }
  }

  Future<void> _showUsbWrite() async {
    final write = widget.onWriteUsb;
    if (write == null) return;
    final candidates = _catalog!.parameters
        .where(
          (parameter) =>
              sigmaUsbWritable.containsKey(parameter.number) &&
              int.tryParse(parameter.values.single.raw) != null,
        )
        .toList();
    if (candidates.isEmpty) return;
    var selected = candidates.first;
    var draft = '';
    String? error;
    var busy = false;
    final success = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final (minimum, maximum) = sigmaUsbWritable[selected.number]!;
          final current = int.parse(selected.values.single.raw);
          return PopScope(
            canPop: !busy,
            child: AlertDialog(
              title: const Text('USB 파라미터 쓰기'),
              content: SizedBox(
                width: 390,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DropdownButton<String>(
                      isExpanded: true,
                      value: selected.number,
                      items: [
                        for (final parameter in candidates)
                          DropdownMenuItem(
                            value: parameter.number,
                            child: Text(
                              '${parameter.number} · ${parameter.name}',
                            ),
                          ),
                      ],
                      onChanged: busy
                          ? null
                          : (number) => setDialogState(() {
                              selected = candidates.firstWhere(
                                (p) => p.number == number,
                              );
                              draft = '';
                              error = null;
                            }),
                    ),
                    Text('현재 원본값 $current · 입력 범위 $minimum–$maximum'),
                    const SizedBox(height: 8),
                    TextField(
                      key: ValueKey(selected.number),
                      onChanged: (value) => draft = value,
                      enabled: !busy,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: '새 원본값'),
                    ),
                    if (error case final message?) Text(message),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: busy ? null : () => Navigator.pop(dialogContext),
                  child: const Text('취소'),
                ),
                FilledButton(
                  onPressed: busy
                      ? null
                      : () async {
                          final value = int.tryParse(draft.trim());
                          if (value == null ||
                              value < minimum ||
                              value > maximum) {
                            setDialogState(() => error = '입력 범위 안의 정수를 입력하세요.');
                            return;
                          }
                          setDialogState(() {
                            busy = true;
                            error = null;
                          });
                          final failure = await write(
                            selected.number,
                            current,
                            value,
                          );
                          if (!dialogContext.mounted) return;
                          setDialogState(() {
                            busy = false;
                            error = failure;
                          });
                          if (failure == null) {
                            Navigator.pop(dialogContext, true);
                          }
                        },
                  child: Text(busy ? '확인 중…' : '장비에 쓰기'),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (mounted && success == true) widget.onReadUsb?.call();
  }

  Future<void> _showCellMenu(
    Offset position,
    SigmaParameter parameter,
    SigmaAxis axis,
    SigmaValue value,
  ) async {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final action = await showMenu<String>(
      context: context,
      position: RelativeRect.fromSize(
        position & const Size(1, 1),
        overlay.size,
      ),
      items: [
        if (!value.isMissing)
          const PopupMenuItem(value: 'copy', child: Text('Copy')),
        const PopupMenuItem(
          value: 'info',
          child: Text('Parameter Information'),
        ),
      ],
    );
    if (!mounted || action == null) return;
    if (action == 'copy') {
      await Clipboard.setData(ClipboardData(text: value.csvText));
    } else {
      await _showInfo(parameter, axis, value);
    }
  }

  Future<void> _showInfo(
    SigmaParameter parameter,
    SigmaAxis axis,
    SigmaValue value,
  ) {
    final spec = findParameterSpec(axis, parameter);
    final numeric = spec?.readRaw(value.raw);
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${parameter.number}   ${parameter.name}'),
        scrollable: true,
        content: SelectionArea(
          child: Text(
            [
              '${axis.model}  ·  ${axis.name}',
              'Unit  ${parameter.unit}',
              if (value.isMissing)
                'Parameter absent from this axis'
              else ...[
                'Raw value  ${value.raw}',
                if (value.register != null && value.hasDescription)
                  'Display value  ${value.display}',
                if (value.register case final register?) ...[
                  if (register.sizeBytes case final size?)
                    'Storage Size  $size bytes',
                  if (register.btoFlag case final flag?) 'BTO Flag  $flag',
                ] else ...[
                  'Description  ${value.display}',
                  'CSV  ${value.csvText}',
                ],
              ],
              if (spec != null) ...[
                'Input Range  ${spec.minRaw}–${spec.maxRaw}',
                'Default Setting  ${spec.defaultRaw}',
                if (numeric != null) 'Setting  ${spec.toPhysical(numeric)}',
                parameterSpecSource,
              ],
            ].join('\n'),
          ),
        ),
        actions: [WinButton('Close', onPressed: () => Navigator.pop(context))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final catalog = _catalog;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
            _searchFocus.requestFocus,
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_editing != null) {
            setState(() {
              _editing = null;
              _message = null;
            });
          }
        },
      },
      child: Material(
        color: Colors.white,
        child: LayoutBuilder(
          builder: (context, size) {
            final sidebar = _categoryVisible && size.maxWidth >= 620;
            return Row(
              children: [
                if (catalog != null && sidebar) _categories(catalog),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _ribbon(catalog != null, sidebar),
                      if (catalog == null)
                        const Expanded(
                          child: Center(
                            child: Text(
                              'Open a parameter CSV, USR, or USRS from Import.',
                            ),
                          ),
                        )
                      else ...[
                        _searchBar(catalog, sidebar),
                        Expanded(child: _table(catalog)),
                      ],
                      if (_message case final message?)
                        ColoredBox(
                          color: const Color(0xFFFFECBA),
                          child: Padding(
                            padding: const EdgeInsets.all(5),
                            child: Text(
                              message,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _ribbon(bool hasData, bool sidebar) {
    final groups = <(String, List<(String, IconData, VoidCallback?)>)>[
      (
        'Read from Servo',
        [
          ('Edited\nParameters', Icons.download, null),
          ('All\nParameters', Icons.download_for_offline, widget.onReadUsb),
        ],
      ),
      (
        'Write to Servo',
        [
          ('Edited\nParameters', Icons.upload, null),
          ('All\nParameters', Icons.upload_file, null),
          ('Save to\nFlash Memory', Icons.bolt, null),
          if (widget.onWriteUsb != null)
            ('USB\nParameter', Icons.usb, _showUsbWrite),
        ],
      ),
      (
        'File',
        [
          ('Import', Icons.folder_open, widget.onImport),
          (
            'Export',
            Icons.ios_share,
            hasData && supportsDesktopSave && !_exporting ? _export : null,
          ),
        ],
      ),
      (
        'Project',
        [
          (
            'Save to\nProject',
            Icons.save,
            hasData && supportsDesktopSave ? () => _stage(save: true) : null,
          ),
          (
            'Read from\nProject',
            Icons.collections_bookmark,
            widget.onProjectOpen,
          ),
        ],
      ),
      (
        'Function',
        [
          ('Initialize', Icons.restore, null),
          (
            'Compare\nand Apply',
            Icons.compare_arrows,
            hasData ? () => _stage(save: false) : null,
          ),
        ],
      ),
    ];
    return ColoredBox(
      color: const Color(0xFFD8DEE4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: EdgeInsets.fromLTRB(7, 3, 0, 2),
              child: Text('SERVOPACK', style: TextStyle(fontSize: 12)),
            ),
          ),
          SizedBox(
            height: 90,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  if (!sidebar && !_categoryVisible)
                    WinButton(
                      'Category ›',
                      onPressed: () => setState(() => _categoryVisible = true),
                    ),
                  for (final (name, actions) in groups)
                    Container(
                      margin: const EdgeInsets.fromLTRB(2, 0, 0, 2),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0xFFF5F9FE), Color(0xFFBCCCDD)],
                        ),
                        border: Border.all(color: winLine),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              for (final (label, icon, action) in actions)
                                _RibbonAction(label, icon, action),
                            ],
                          ),
                          Text(name, style: const TextStyle(fontSize: 11)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<(String, String)> _groups(SigmaCatalog catalog) {
    final groups =
        catalog.parameters.map((p) => _categoryGroup(p.group)).toSet().toList()
          ..sort();
    return [
      for (final group in groups)
        (
          group,
          switch (group) {
            'Pn0xx' => 'Function Selection(Pn0xx-)',
            'Pn1xx' => 'Gain(Pn1xx-)',
            'Pn2xx' => 'Position(Pn2xx-)',
            'Pn3xx' => 'Speed(Pn3xx-)',
            'Pn4xx' => 'Torque(Pn4xx-)',
            'Pn5xx' => 'Sequence(Pn5xx-)',
            'Pn8xx' => 'Mechatrolink(Pn8xx-)',
            'PnAxx' => 'Common Parameters(PnAxx-)',
            _ => group,
          },
        ),
    ];
  }

  Widget _categories(SigmaCatalog catalog) => Container(
    width: 176,
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(right: BorderSide(color: navy, width: 9)),
    ),
    child: ListView(
      padding: const EdgeInsets.all(3),
      children: [
        ColoredBox(
          color: navy,
          child: Row(
            children: [
              const Expanded(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    'Category',
                    style: TextStyle(fontSize: 12, color: Colors.white),
                  ),
                ),
              ),
              InkWell(
                onTap: () => setState(() => _categoryVisible = false),
                child: const Icon(
                  Icons.chevron_left,
                  size: 18,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
        _category(null, 'All constant number'),
        for (final (value, label) in _groups(catalog)) _category(value, label),
        const SizedBox(height: 6),
        const ColoredBox(
          color: navy,
          child: Padding(
            padding: EdgeInsets.only(left: 4),
            child: Text(
              'Display Settings',
              style: TextStyle(fontSize: 12, color: Colors.white),
            ),
          ),
        ),
        _toggle(
          'Hierarchy',
          _hierarchy,
          (value) => setState(() => _hierarchy = value),
        ),
        _toggle(
          'Descriptions',
          _descriptions,
          (value) => setState(() => _descriptions = value),
        ),
      ],
    ),
  );

  Widget _category(String? group, String label) => Material(
    color: _group == group ? headerBlue : Colors.white,
    child: InkWell(
      onTap: () => _refilter(() => _group = group),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
        child: Text(
          label,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            color: _group == group ? Colors.white : Colors.black,
          ),
        ),
      ),
    ),
  );

  Widget _toggle(String label, bool value, ValueChanged<bool> onChanged) =>
      SizedBox(
        height: 28,
        child: Row(
          children: [
            SizedBox(
              width: 28,
              child: Checkbox(
                value: value,
                onChanged: (value) => onChanged(value == true),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
            Expanded(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),
      );

  Widget _searchBar(SigmaCatalog catalog, bool sidebar) => Container(
    height: 35,
    color: const Color(0xFFE4E7EA),
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
    child: Row(
      children: [
        if (!sidebar)
          PopupMenuButton<String>(
            tooltip: 'Category',
            padding: EdgeInsets.zero,
            onSelected: (value) =>
                _refilter(() => _group = value.isEmpty ? null : value),
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: '',
                child: Text('All constant number'),
              ),
              for (final (value, label) in _groups(catalog))
                PopupMenuItem(value: value, child: Text(label)),
            ],
            icon: const Icon(Icons.filter_list, size: 18),
          ),
        Expanded(
          child: TextField(
            controller: _search,
            focusNode: _searchFocus,
            style: const TextStyle(fontSize: 12),
            onChanged: (_) => _refilter(() {}),
            decoration: const InputDecoration(
              hintText: 'Find parameter',
              contentPadding: EdgeInsets.fromLTRB(6, 2, 6, 2),
            ),
          ),
        ),
        if (_search.text.isNotEmpty)
          IconButton(
            tooltip: 'Clear search',
            padding: EdgeInsets.zero,
            onPressed: () => _refilter(_search.clear),
            icon: const Icon(Icons.close, size: 15),
          ),
      ],
    ),
  );

  String _categoryGroup(String group) => switch (group) {
    'Pn6xx' => 'Pn5xx',
    'PnBxx' => 'PnAxx',
    _ => group,
  };

  List<(int?, String?)> _visibleRows(SigmaCatalog catalog, List<int> rows) {
    if (!_hierarchy) return [for (final row in rows) (row, null)];
    final result = <(int?, String?)>[];
    String? previous;
    for (final row in rows) {
      final number = catalog.parameters[row].number;
      final dot = number.indexOf('.');
      final parent = dot < 0 ? null : number.substring(0, dot);
      if (parent != null && previous != parent) result.add((null, parent));
      if (parent == null ||
          !_collapsed.contains(parent) ||
          _search.text.isNotEmpty) {
        result.add((row, parent));
      }
      previous = parent;
    }
    return result;
  }

  Widget _table(SigmaCatalog catalog) {
    final terms = _search.text
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((v) => v.isNotEmpty)
        .toList();
    final rows = [
      for (final (index, parameter) in catalog.parameters.indexed)
        if ((_group == null || _categoryGroup(parameter.group) == _group) &&
            terms.every(
              (term) =>
                  parameter.searchText.contains(term) ||
                  parameter.values.any((v) => v.searchText.contains(term)),
            ))
          index,
    ];
    final selected = rows.contains(_selectedRow)
        ? _selectedRow
        : rows.firstOrNull;
    final displayed = _visibleRows(catalog, rows);
    return ColoredBox(
      color: const Color(0xFF696969),
      child: LayoutBuilder(
        builder: (context, size) {
          final width = math.max(
            size.maxWidth,
            450.0 + 180 * catalog.axes.length,
          );
          final valueWidth = math.max(
            180.0,
            (width - 450) / catalog.axes.length,
          );
          final rowWidth = 450 + valueWidth * catalog.axes.length;
          return Scrollbar(
            controller: _horizontal,
            thumbVisibility: rowWidth > size.maxWidth,
            notificationPredicate: (notification) =>
                notification.metrics.axis == Axis.horizontal,
            child: SingleChildScrollView(
              controller: _horizontal,
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: rowWidth,
                height: size.maxHeight,
                child: Column(
                  children: [
                    SizedBox(
                      height: 46,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _header('', 25),
                          _header('No.', 122),
                          _header('Name', 240),
                          _header('Unit', 63),
                          for (final (i, axis) in catalog.axes.indexed)
                            InkWell(
                              onTap: () {
                                widget.onAxis(i);
                                setState(() => _editing = null);
                              },
                              child: SizedBox(
                                width: valueWidth,
                                child: Column(
                                  children: [
                                    Expanded(
                                      child: _header(
                                        axis.model,
                                        valueWidth,
                                        active: i == widget.axis,
                                      ),
                                    ),
                                    Expanded(
                                      child: _header(
                                        axis.name,
                                        valueWidth,
                                        active: i == widget.axis,
                                        centered: true,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: rows.isEmpty
                          ? const Center(
                              child: Text(
                                'No parameters match.',
                                style: TextStyle(color: Colors.white),
                              ),
                            )
                          : ListView.builder(
                              controller: _scroll,
                              itemExtent: 24,
                              itemCount: displayed.length,
                              itemBuilder: (_, index) {
                                final (row, parent) = displayed[index];
                                return row == null
                                    ? _groupRow(parent!, catalog, valueWidth)
                                    : _row(catalog, row, selected, valueWidth);
                              },
                            ),
                    ),
                    Container(
                      height: 22,
                      alignment: Alignment.centerLeft,
                      color: const Color(0xFFF1F1F1),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        '${rows.length} / ${catalog.parameters.length} · ${widget.snapshot!.source}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _header(
    String label,
    double width, {
    bool active = false,
    bool centered = false,
  }) => Container(
    width: width,
    alignment: centered ? Alignment.center : Alignment.centerLeft,
    padding: const EdgeInsets.symmetric(horizontal: 4),
    decoration: BoxDecoration(
      color: active ? gridGold : headerBlue,
      border: const Border(
        right: BorderSide(color: winLine),
        bottom: BorderSide(color: winLine),
      ),
    ),
    child: Text(
      label,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 12,
        color: active ? Colors.black : Colors.white,
      ),
    ),
  );

  Widget _groupRow(String parent, SigmaCatalog catalog, double width) {
    const shade = Color(0xFFB8B8B8);
    final collapsed = _collapsed.contains(parent);
    final name =
        catalog.parameters.where((p) => p.number == parent).firstOrNull?.name ??
        '';
    return GestureDetector(
      onTap: () => setState(() {
        _editing = null;
        if (collapsed) {
          _collapsed.remove(parent);
        } else {
          _collapsed.add(parent);
        }
      }),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _cell('', 25, shade),
          _cell('${collapsed ? '+' : '−'} $parent', 122, shade),
          _cell(name, 240, shade),
          _cell('', 63, shade),
          for (final _ in catalog.axes) _cell('', width, shade),
        ],
      ),
    );
  }

  Widget _row(SigmaCatalog catalog, int index, int? selected, double width) {
    final p = catalog.parameters[index];
    final baseline = widget.snapshot!.catalog.parameters[index];
    final gray = index == selected ? gridGold : const Color(0xFFDEDEDE);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          onTap: () => _select(index, widget.axis),
          onDoubleTap: () =>
              _showInfo(p, catalog.axes[widget.axis], p.values[widget.axis]),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _cell(p.marker, 25, gray),
              _cell(
                _hierarchy && p.number.contains('.')
                    ? '    ${p.number.substring(p.number.indexOf('.') + 1)}'
                    : p.number,
                122,
                gray,
              ),
              _cell(p.name, 240, gray),
              _cell(p.unit, 63, gray),
            ],
          ),
        ),
        for (final (i, axis) in catalog.axes.indexed)
          _valueCell(
            p,
            axis,
            i,
            index,
            selected,
            width,
            baseline.values[i].csvText != p.values[i].csvText,
          ),
      ],
    );
  }

  Widget _valueCell(
    SigmaParameter p,
    SigmaAxis axis,
    int axisIndex,
    int row,
    int? selected,
    double width,
    bool edited,
  ) {
    final value = p.values[axisIndex];
    if (_editing == (row, axisIndex)) {
      return SizedBox(
        width: width,
        child: TextField(
          controller: _editor,
          autofocus: true,
          onSubmitted: (text) => _commit(row, axisIndex, text),
          style: const TextStyle(fontSize: 12),
          decoration: const InputDecoration(
            contentPadding: EdgeInsets.symmetric(horizontal: 3),
            border: OutlineInputBorder(borderRadius: BorderRadius.zero),
          ),
        ),
      );
    }
    final spec = findParameterSpec(axis, p);
    final displayRaw = spec?.readRaw(value.raw);
    final tip = [
      if (spec != null) ...[
        'Input Range: ${spec.minRaw} - ${spec.maxRaw}',
        'Default Setting: ${spec.defaultRaw}',
        if (displayRaw != null) 'Setting: ${spec.toPhysical(displayRaw)}',
      ],
      if (value.isMissing) 'Parameter absent from this axis',
      if (value.register case final register?) ...[
        'Register metadata',
        if (register.sizeBytes case final size?) '$size bytes',
        if (register.btoFlag case final flag?) 'BTO Flag $flag',
      ],
      if (value.csvText.isNotEmpty) value.csvText,
    ].join('\n');
    final selectedCell = row == selected && axisIndex == widget.axis;
    final cell = GestureDetector(
      onTap: () => _select(row, axisIndex),
      onDoubleTap: () => _startEdit(row, axisIndex),
      onSecondaryTapDown: (event) =>
          _showCellMenu(event.globalPosition, p, axis, value),
      onLongPress: () => _showInfo(p, axis, value),
      child: _cell(
        value.isMissing
            ? '—'
            : _descriptions && value.hasDescription
            ? value.csvText
            : value.raw,
        width,
        edited
            ? const Color(0xFFB9E7B0)
            : selectedCell
            ? const Color(0xFFB9DCE6)
            : Colors.white,
        selected: selectedCell,
      ),
    );
    return tip.isEmpty ? cell : Tooltip(message: tip, child: cell);
  }

  Widget _cell(
    String content,
    double width,
    Color color, {
    bool selected = false,
  }) => Container(
    width: width,
    alignment: Alignment.centerLeft,
    padding: const EdgeInsets.symmetric(horizontal: 4),
    decoration: BoxDecoration(
      color: color,
      border: selected
          ? Border.all(color: Colors.black87)
          : const Border(
              right: BorderSide(color: winLine),
              bottom: BorderSide(color: winLine),
            ),
    ),
    child: Text(
      content,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 12, color: Colors.black),
    ),
  );
}

class _RibbonAction extends StatelessWidget {
  const _RibbonAction(this.label, this.icon, this.onTap);
  final String label;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = onTap == null ? const Color(0xFF858D94) : headerBlue;
    return InkWell(
      onTap: onTap,
      child: SizedBox(
        width: 65,
        height: 67,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.start,
          children: [
            const SizedBox(height: 3),
            Icon(icon, color: color, size: 28),
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, height: 1.15, color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
