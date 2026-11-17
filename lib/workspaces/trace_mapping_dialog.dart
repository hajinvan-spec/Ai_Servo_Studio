import 'package:material_ui/material_ui.dart';

import '../engineering/trace_analysis.dart';

class TraceMappingDialog extends StatefulWidget {
  const TraceMappingDialog({super.key, required this.table});

  final TraceCsvTable table;

  @override
  State<TraceMappingDialog> createState() => _TraceMappingDialogState();
}

class _TraceMappingDialogState extends State<TraceMappingDialog> {
  late final _headers = [
    for (final (index, row) in widget.table.rows.take(50).indexed)
      if (index + 1 < widget.table.rows.length &&
          row.where((value) => value.trim().isNotEmpty).length >= 2)
        index,
  ];
  late int? _header = _headers.firstOrNull;
  int? _firstSample;
  int? _timeColumn;
  TraceTimeUnit? _timeUnit;
  final _channels = <int>{};

  @override
  Widget build(BuildContext context) {
    final header = _header;
    final row = header == null ? const <String>[] : widget.table.rows[header];
    final firstSample = header == null ? null : _firstSample ?? header + 1;
    final sampleRows = [
      if (header != null)
        for (
          var i = header + 1;
          i < widget.table.rows.length && i <= header + 12;
          i++
        )
          i,
    ];
    final next = firstSample == null ? null : widget.table.rows[firstSample];
    final columns = [
      for (final (index, value) in row.indexed)
        if (value.trim().isNotEmpty) index,
    ];
    final ready =
        header != null &&
        firstSample != null &&
        _timeColumn != null &&
        _timeUnit != null &&
        _channels.isNotEmpty;
    return AlertDialog(
      title: const Text('트레이스 CSV 열 지정'),
      scrollable: true,
      content: SizedBox(
        width: 455,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_headers.isEmpty)
              const Text('첫 50개 CSV 레코드에서 헤더로 쓸 수 있는 행을 찾지 못했습니다.')
            else ...[
              const Text('헤더가 있는 CSV 레코드'),
              DropdownButton<int>(
                isExpanded: true,
                value: header,
                items: [
                  for (final index in _headers)
                    DropdownMenuItem(
                      value: index,
                      child: Text(
                        '${index + 1} · ${widget.table.rows[index].take(3).join(' / ')}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) => setState(() {
                  _header = value;
                  _firstSample = null;
                  _timeColumn = null;
                  _timeUnit = null;
                  _channels.clear();
                }),
              ),
              const Text('첫 샘플이 있는 CSV 레코드'),
              DropdownButton<int>(
                isExpanded: true,
                value: firstSample,
                items: [
                  for (final index in sampleRows)
                    DropdownMenuItem(
                      value: index,
                      child: Text(
                        '${index + 1} · ${widget.table.rows[index].take(3).join(' / ')}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) => setState(() => _firstSample = value),
              ),
              const Text('시간 열 및 단위'),
              DropdownButton<int>(
                isExpanded: true,
                value: _timeColumn,
                hint: const Text('시간 열 선택'),
                items: [
                  for (final index in columns)
                    DropdownMenuItem(
                      value: index,
                      child: Text(
                        '${index + 1} · ${row[index]}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) => setState(() {
                  _timeColumn = value;
                  _channels.remove(value);
                }),
              ),
              DropdownButton<TraceTimeUnit>(
                isExpanded: true,
                value: _timeUnit,
                hint: const Text('시간 단위 선택'),
                items: [
                  for (final unit in TraceTimeUnit.values)
                    DropdownMenuItem(value: unit, child: Text(unit.symbol)),
                ],
                onChanged: (unit) => setState(() => _timeUnit = unit),
              ),
              const SizedBox(height: 10),
              const Text('측정 채널 (최대 16개)'),
              for (final index in columns)
                if (index != _timeColumn)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text('${index + 1} · ${row[index]}'),
                    subtitle: next == null || index >= next.length
                        ? null
                        : Text(next[index]),
                    value: _channels.contains(index),
                    onChanged:
                        !_channels.contains(index) && _channels.length >= 16
                        ? null
                        : (selected) => setState(() {
                            if (selected == true) {
                              _channels.add(index);
                            } else {
                              _channels.remove(index);
                            }
                          }),
                  ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: !ready
              ? null
              : () => Navigator.pop<TraceCsvMapping>(context, (
                  header: header,
                  firstSample: firstSample,
                  timeColumn: _timeColumn!,
                  timeUnit: _timeUnit!,
                  channels: _channels.toList()..sort(),
                )),
          child: const Text('가져오기'),
        ),
      ],
    );
  }
}
