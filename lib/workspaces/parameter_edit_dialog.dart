import 'package:material_ui/material_ui.dart';

import '../engineering/parameter_spec.dart';
import '../sigma_csv.dart';

typedef OfflineParameterEdit = ({int row, String raw});

class ParameterEditDialog extends StatefulWidget {
  const ParameterEditDialog({
    super.key,
    required this.entries,
    required this.axis,
    required this.axisIndex,
  });

  final List<EditableParameter> entries;
  final SigmaAxis axis;
  final int axisIndex;

  @override
  State<ParameterEditDialog> createState() => _ParameterEditDialogState();
}

class _ParameterEditDialogState extends State<ParameterEditDialog> {
  late EditableParameter _entry = widget.entries.first;
  late final _raw = TextEditingController(
    text: _entry.parameter.values[widget.axisIndex].raw,
  );

  @override
  void dispose() {
    _raw.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final spec = _entry.spec;
    final error = spec.validationError(_raw.text);
    return AlertDialog(
      title: const Text('오프라인 비교값 편집'),
      scrollable: true,
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('${widget.axis.model} · ${widget.axis.name}'),
            const SizedBox(height: 10),
            DropdownButton<int>(
              value: _entry.row,
              isExpanded: true,
              items: [
                for (final entry in widget.entries)
                  DropdownMenuItem(
                    value: entry.row,
                    child: Text(
                      '${entry.parameter.number} · ${entry.parameter.name}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (row) => setState(() {
                _entry = widget.entries.firstWhere((entry) => entry.row == row);
                _raw.text = _entry.parameter.values[widget.axisIndex].raw;
              }),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _raw,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: '원본값 (10진 정수)',
                errorText: error,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            Text(
              '허용 범위 ${spec.minRaw}~${spec.maxRaw} · 문서 기본값 ${spec.defaultRaw}',
            ),
            if (error == null)
              Text('환산값 ${spec.toPhysical(spec.readRaw(_raw.text)!)}'),
            const SizedBox(height: 8),
            const Text(parameterSpecSource),
            const Text('변경값은 현재 프로젝트의 비교 스냅샷에 저장됩니다.'),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: error == null
              ? () => Navigator.pop<OfflineParameterEdit>(context, (
                  row: _entry.row,
                  raw: _raw.text,
                ))
              : null,
          child: const Text('비교 스냅샷에 반영'),
        ),
      ],
    );
  }
}
