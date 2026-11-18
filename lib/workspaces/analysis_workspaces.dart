import 'dart:convert';
import 'dart:math' as math;

import 'package:csv/csv.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../engineering/sigmawin_trace.dart';
import '../engineering/parameter_project.dart';
import '../engineering/step_response.dart';
import '../engineering/trace_analysis.dart';
import '../engineering/trace_overlap.dart';
import '../studio_files.dart';
import '../online/sigma_usb_data.dart';
import 'signal_chart.dart';
import 'sigmawin_shell.dart';
import 'trace_mapping_dialog.dart';
import 'trace_overlap_panel.dart';

class TraceWorkspace extends StatefulWidget {
  const TraceWorkspace({
    super.key,
    this.onTuning,
    this.usbModel,
    this.onStartUsbTrace,
  });

  final ValueChanged<TraceCapture>? onTuning;
  final String? usbModel;
  final VoidCallback? onStartUsbTrace;

  @override
  TraceWorkspaceState createState() => TraceWorkspaceState();
}

class TraceWorkspaceState extends State<TraceWorkspace> {
  static const _colors = [
    Color(0xFF3CFA11),
    Color(0xFFFF55FF),
    Color(0xFFEEEE18),
    Color(0xFF78D2FF),
  ];

  final _history = <TraceCapture>[];
  final _overlapHistory = <int>[];
  bool _showOverlap = false;
  TraceCapture? _current;
  String? _channel;
  TraceAnalysis? _analysis;
  Map<String, List<Offset>> _curves = {};
  List<Offset> _spectrum = const [];
  String? _error;
  bool _busy = false;
  bool _fft = false;
  bool _showHistory = true;
  bool _cursorMode = false;
  bool _zoomMode = false;
  int? _cursor;
  int? _zoomStart;
  (int, int)? _range;

  Future<void> openCapture(TraceCapture capture) =>
      _run(() => _selectCapture(capture, isNew: true));

  Future<void> _run(Future<void> Function() task) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await task();
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not read or analyze the trace.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open() => _run(() async {
    final file = await openFile(
      acceptedTypeGroups: [
        defaultTargetPlatform == TargetPlatform.iOS
            ? iosTraceFiles
            : traceFiles,
      ],
    );
    if (file == null) return;
    final table = await compute(readTraceCsv, await file.readAsBytes());
    if (!mounted) return;
    var recording = await compute(parseSigmaWinTrace, table);
    if (!mounted) return;
    if (recording == null) {
      final mapping =
          table.portableMapping ??
          await showDialog<TraceCsvMapping>(
            context: context,
            builder: (_) => TraceMappingDialog(table: table),
          );
      if (!mounted || mapping == null) return;
      recording = await compute(mapTraceCsv, (table: table, mapping: mapping));
    }
    final capture = (name: file.name, recording: recording!);
    await _selectCapture(capture, isNew: true);
  });

  Future<void> _selectCapture(
    TraceCapture capture, {
    bool isNew = false,
  }) async {
    final channel = capture.recording.channels.keys.first;
    final analysis = await _measure(capture.recording, channel);
    if (!mounted) return;
    setState(() {
      if (isNew) _history.add(capture);
      _current = capture;
      _showOverlap = false;
      if (capture.recording.isHostSampled) _fft = false;
      _channel = channel;
      _cursor = null;
      _cursorMode = false;
      _range = null;
      _zoomStart = null;
      _zoomMode = false;
      _curves = {
        for (final name in capture.recording.channels.keys.take(4))
          name: _points(capture.recording, name),
      };
      _setAnalysis(analysis);
    });
  }

  Future<void> _selectChannel(String name) => _run(() async {
    final capture = _current!;
    final analysis = await _measure(capture.recording, name);
    if (!mounted) return;
    setState(() {
      _channel = name;
      _setAnalysis(analysis);
    });
  });

  Future<TraceAnalysis> _measure(TraceRecording recording, String channel) =>
      compute(_measureChannel, (
        samples: recording.channels[channel]!,
        sampleRateHz: recording.sampleRateHz,
      ));

  void _setAnalysis(TraceAnalysis analysis) {
    _analysis = analysis;
    _spectrum = [
      for (final bin in analysis.spectrum)
        Offset(bin.frequencyHz, bin.amplitude),
    ];
  }

  List<Offset> _points(TraceRecording recording, String name) {
    final signal = recording.channels[name]!;
    return [
      for (var i = 0; i < signal.length; i++)
        Offset(recording.seconds[i] * 1000, signal[i]),
    ];
  }

  void _toggleOverlap(int index) => setState(() {
    if (!_overlapHistory.remove(index) && _overlapHistory.length < 10) {
      _overlapHistory.add(index);
    }
    _showOverlap = _overlapHistory.isNotEmpty;
  });

  void _toggle(String name) => setState(() {
    if (_curves.containsKey(name)) {
      _curves.remove(name);
    } else if (_curves.length < 4) {
      _curves[name] = _points(_current!.recording, name);
    }
  });

  void _pickSample(double fraction) {
    final time = _current!.recording.seconds;
    final (a, b) = _range ?? (0, time.length - 1);
    final target = time[a] + (time[b] - time[a]) * fraction;
    var low = a;
    var high = b;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      if (time[middle] < target) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    final sample = low > a && target - time[low - 1] < time[low] - target
        ? low - 1
        : low;
    setState(() {
      if (_zoomMode) {
        final first = _zoomStart;
        if (first == null) {
          _zoomStart = sample;
        } else if (first != sample) {
          _range = first < sample ? (first, sample) : (sample, first);
          _zoomMode = false;
          _zoomStart = null;
          _cursor = null;
        }
      } else {
        _cursor = sample;
      }
    });
  }

  double? _cursorPosition(TraceRecording recording) {
    final index = _zoomStart ?? (_cursorMode ? _cursor : null);
    if (index == null) return null;
    final (a, b) = _range ?? (0, recording.seconds.length - 1);
    final time = recording.seconds;
    return (time[index] - time[a]) / (time[b] - time[a]);
  }

  List<Offset> _visible(List<Offset> full) =>
      _range == null ? full : full.sublist(_range!.$1, _range!.$2 + 1);

  Future<void> _saveCsv() => _run(() async {
    final recording = _current!.recording;
    final path = await getSaveLocation(
      acceptedTypeGroups: const [csvFiles],
      suggestedName: 'trace.csv',
    );
    if (path == null) return;
    final contents = await compute(_encodeTrace, recording);
    await XFile.fromData(utf8.encode(contents)).saveTo(path.path);
  });

  void _conditions() {
    final capture = _current!;
    final recording = capture.recording;
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Measurement Conditions'),
        content: Text(
          '${capture.name}\n'
          'Samples: ${recording.seconds.length}\n'
          '${recording.isHostSampled ? 'Average host sampling rate' : 'Sampling Rate'}: ${_number(recording.sampleRateHz)} Hz\n'
          'Sampling Interval: ${_number(1000 / recording.sampleRateHz)} ms\n'
          'Channels: ${recording.channels.length}',
        ),
        actions: [WinButton('Close', onPressed: () => Navigator.pop(context))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xFFF1F1F1),
    child: Column(
      children: [
        SizedBox(
          height: 34,
          width: double.infinity,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                const SizedBox(width: 4),
                WinButton(
                  'Open',
                  icon: Icons.folder_open,
                  onPressed: _busy ? null : _open,
                ),
                const SizedBox(width: 4),
                WinButton(
                  'Save to CSV',
                  icon: Icons.save_alt,
                  onPressed:
                      !_busy &&
                          !_showOverlap &&
                          _current != null &&
                          supportsDesktopSave
                      ? _saveCsv
                      : null,
                ),
                const SizedBox(width: 4),
                WinButton(
                  'Measurement Conditions',
                  icon: Icons.info_outline,
                  onPressed: _current == null || _showOverlap
                      ? null
                      : _conditions,
                ),
                const SizedBox(width: 4),
                WinButton(
                  _fft ? 'Trace Graph' : 'FFT',
                  icon: Icons.show_chart,
                  onPressed:
                      _current == null ||
                          _showOverlap ||
                          _current!.recording.isHostSampled
                      ? null
                      : () => setState(() => _fft = !_fft),
                ),
                if (!_showOverlap &&
                    _current?.recording.isHostSampled == true &&
                    _current!.recording.channels.containsKey(
                      usbFeedbackSpeed,
                    ) &&
                    _current!.recording.channels.containsKey(usbReferenceSpeed))
                  WinButton(
                    '튜닝 분석',
                    icon: Icons.insights,
                    onPressed: widget.onTuning == null
                        ? null
                        : () => widget.onTuning!(_current!),
                  ),
              ],
            ),
          ),
        ),
        if (_busy) const LinearProgressIndicator(minHeight: 2),
        if (_error case final message?)
          Padding(padding: const EdgeInsets.all(5), child: Text(message)),
        Expanded(
          child: LayoutBuilder(
            builder: (context, size) {
              final wide = size.maxWidth >= 640;
              return Row(
                children: [
                  if (wide && _showHistory) _historyPanel(),
                  Expanded(child: _graph(wide)),
                  if (!wide)
                    PopupMenuButton<int>(
                      tooltip: 'Trace History',
                      enabled: _history.isNotEmpty,
                      onSelected: _toggleOverlap,
                      itemBuilder: (_) => [
                        for (final (i, capture) in _history.indexed)
                          CheckedPopupMenuItem(
                            value: i,
                            checked: _overlapHistory.contains(i),
                            child: Text(capture.name),
                          ),
                      ],
                    ),
                ],
              );
            },
          ),
        ),
      ],
    ),
  );

  Widget _historyPanel() => Container(
    width: 158,
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(right: BorderSide(color: navy, width: 7)),
    ),
    child: ListView(
      padding: const EdgeInsets.all(5),
      children: [
        const WinButton('Setting', icon: Icons.settings),
        const SizedBox(height: 6),
        WinButton(
          'Start',
          icon: Icons.play_arrow,
          onPressed: _busy ? null : widget.onStartUsbTrace,
        ),
        const SizedBox(height: 9),
        const Text('Trace Target', style: TextStyle(fontSize: 12)),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text(
            widget.usbModel ?? 'Offline',
            style: const TextStyle(fontSize: 11, color: Colors.black54),
          ),
        ),
        Row(
          children: [
            const Expanded(
              child: Text('History', style: TextStyle(fontSize: 12)),
            ),
            InkWell(
              onTap: () => setState(() => _showHistory = false),
              child: const Icon(Icons.chevron_left, size: 18),
            ),
          ],
        ),
        const Divider(height: 7),
        const Text('Import File', style: TextStyle(fontSize: 11)),
        for (final (index, capture) in _history.indexed)
          Material(
            color: identical(capture.recording, _current?.recording)
                ? activeCyan
                : Colors.white,
            child: Row(
              children: [
                SizedBox(
                  width: 29,
                  child: Checkbox(
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    value: _overlapHistory.contains(index),
                    onChanged:
                        !_overlapHistory.contains(index) &&
                            _overlapHistory.length >= 10
                        ? null
                        : (_) => _toggleOverlap(index),
                    semanticLabel: 'Overlap ${capture.name}',
                  ),
                ),
                if (_overlapHistory.firstOrNull == index)
                  const Tooltip(
                    message: 'Overlap reference',
                    child: Icon(Icons.flag, size: 12),
                  ),
                Expanded(
                  child: InkWell(
                    onTap: _busy
                        ? null
                        : () => _run(() => _selectCapture(capture)),
                    child: Padding(
                      padding: const EdgeInsets.all(5),
                      child: Text(
                        capture.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );

  Widget _graph(bool wide) {
    final capture = _current;
    final analysis = _analysis;
    return ColoredBox(
      color: const Color(0xFF272727),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: const Color(0xFFBDBDBD),
            alignment: Alignment.centerLeft,
            height: 25,
            padding: const EdgeInsets.symmetric(horizontal: 5),
            child: Row(
              children: [
                if (wide && !_showHistory)
                  InkWell(
                    onTap: () => setState(() => _showHistory = true),
                    child: const Icon(Icons.chevron_right, size: 19),
                  ),
                InkWell(
                  onTap: () => setState(() => _showOverlap = false),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4),
                    child: Text('Import File', style: TextStyle(fontSize: 12)),
                  ),
                ),
                if (_overlapHistory.isNotEmpty)
                  InkWell(
                    onTap: () => setState(() => _showOverlap = true),
                    child: ColoredBox(
                      color: _showOverlap
                          ? activeCyan
                          : const Color(0xFFD3D3D3),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Text('Overlap', style: TextStyle(fontSize: 12)),
                      ),
                    ),
                  ),
                if (capture != null && !_showOverlap)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 10),
                      child: Text(
                        capture.name,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (_showOverlap)
            Expanded(
              child: TraceOverlapPanel(
                captures: [
                  for (final index in _overlapHistory) _history[index],
                ],
              ),
            )
          else if (capture == null || analysis == null)
            const Expanded(
              child: Center(
                child: Text(
                  'Open a trace CSV or STD file.',
                  style: TextStyle(color: Colors.white70),
                ),
              ),
            )
          else ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Wrap(
                spacing: 14,
                runSpacing: 4,
                children: [
                  _reading(
                    'Sampling',
                    '${_number(capture.recording.sampleRateHz)} Hz',
                  ),
                  _reading('Mean', _number(analysis.mean)),
                  _reading('RMS', _number(analysis.rms)),
                  _reading('P-P', _number(analysis.peakToPeak)),
                  if (_fft && analysis.dominant != null)
                    _reading(
                      'Peak',
                      '${_number(analysis.dominant!.frequencyHz)} Hz',
                    ),
                ],
              ),
            ),
            if (!_fft)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 5,
                  runSpacing: 3,
                  children: [
                    WinButton(
                      _range == null
                          ? (_zoomMode ? 'Cancel Zoom' : 'Zoom In')
                          : 'Display All',
                      icon: Icons.zoom_in,
                      onPressed: _curves.isEmpty
                          ? null
                          : () => setState(() {
                              if (_range != null) {
                                _range = null;
                              } else {
                                _zoomMode = !_zoomMode;
                              }
                              _zoomStart = null;
                            }),
                    ),
                    WinButton(
                      _cursorMode ? 'Hide Cursor' : 'Cursor',
                      icon: Icons.my_location,
                      onPressed: _curves.isEmpty
                          ? null
                          : () => setState(() {
                              _cursorMode = !_cursorMode;
                              _zoomMode = false;
                              _zoomStart = null;
                            }),
                    ),
                    if (_zoomMode)
                      _reading('Zoom', 'Select both ends of the time range.')
                    else if (_cursorMode && _cursor != null)
                      _reading(
                        'Cursor',
                        '${_number(capture.recording.seconds[_cursor!] * 1000)} ms · '
                            '${_number(capture.recording.channels[_channel]![_cursor!])}',
                      ),
                  ],
                ),
              ),
            Expanded(
              child: SignalChart(
                dark: true,
                height: double.infinity,
                independentScales: !_fft,
                onTimeFraction: !_fft && (_cursorMode || _zoomMode)
                    ? _pickSample
                    : null,
                cursorFraction: _fft
                    ? null
                    : _cursorPosition(capture.recording),
                xUnit: _fft ? 'Hz' : 'ms',
                label: _fft ? 'FFT Spectrum' : 'Trace Graph',
                series: _fft
                    ? [(color: _colors.first, points: _spectrum)]
                    : [
                        for (final (i, curve) in _curves.values.indexed)
                          (color: _colors[i], points: _visible(curve)),
                      ],
              ),
            ),
            _channelControls(capture),
          ],
        ],
      ),
    );
  }

  Widget _channelControls(TraceCapture capture) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    color: const Color(0xFF383838),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_fft)
          SizedBox(
            height: 28,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final name in capture.recording.channels.keys)
                  Padding(
                    padding: const EdgeInsets.only(right: 9),
                    child: InkWell(
                      onTap: () => _toggle(name),
                      child: Row(
                        children: [
                          Icon(
                            _curves.containsKey(name)
                                ? Icons.check_box
                                : Icons.check_box_outline_blank,
                            color: _curves.containsKey(name)
                                ? _colors[_curves.keys.toList().indexOf(name)]
                                : Colors.grey,
                            size: 16,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            name,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        SizedBox(
          height: 32,
          child: DropdownButton<String>(
            value: _channel,
            isExpanded: true,
            dropdownColor: const Color(0xFF383838),
            style: const TextStyle(color: Colors.white, fontSize: 12),
            items: [
              for (final name in capture.recording.channels.keys)
                DropdownMenuItem(
                  value: name,
                  child: Text(
                    'Analysis: $name',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: _busy
                ? null
                : (name) {
                    if (name != null) _selectChannel(name);
                  },
          ),
        ),
      ],
    ),
  );

  Widget _reading(String label, String value) => Text(
    '$label  $value',
    style: const TextStyle(color: Colors.white, fontSize: 11),
  );
}

String _encodeTrace(TraceRecording recording) => Csv().encode([
  [
    recording.isHostSampled ? 'usb_time_s' : 'time_s',
    ...recording.channels.keys,
  ],
  for (final (i, time) in recording.seconds.indexed)
    [time, for (final channel in recording.channels.values) channel[i]],
]);

TraceAnalysis _measureChannel(
  ({List<double> samples, double sampleRateHz}) input,
) => analyzeTraceChannel(input.samples, input.sampleRateHz);

String _number(double value) => value.toStringAsPrecision(4);

class SimulationWorkspace extends StatefulWidget {
  const SimulationWorkspace({
    super.key,
    this.measuredTrace,
    this.usbParameters,
  });

  final TraceCapture? measuredTrace;
  final ParameterSnapshot? usbParameters;

  @override
  State<SimulationWorkspace> createState() => _SimulationWorkspaceState();
}

class _SimulationWorkspaceState extends State<SimulationWorkspace> {
  double _frequency = 3;
  double _damping = 0.7;
  double _referenceFrequency = 3;
  double _referenceDamping = 0.35;
  late StepResponse _reference = _simulate(
    _referenceFrequency,
    _referenceDamping,
  );
  late StepResponse _candidate = _simulate(_frequency, _damping);

  StepResponse _simulate(double frequency, double damping) =>
      simulateStepResponse(naturalFrequencyHz: frequency, damping: damping);

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    String result(StepResponse response) {
      final settling = response.settlingSeconds;
      return '오버슈트 ${response.overshootPercent.toStringAsFixed(1)}% · '
          '정착 ${settling == null ? '2초 내 미확인' : '${settling.toStringAsFixed(3)}초'}';
    }

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        if (widget.measuredTrace case final capture?)
          _measuredTracking(capture),
        if (widget.usbParameters case final snapshot?) ...[
          Text(
            'USB에서 읽은 튜닝 파라미터',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          for (final parameter in snapshot.catalog.parameters)
            if (const {
              'Pn100',
              'Pn101',
              'Pn102',
              'Pn103',
            }.contains(parameter.number))
              Text(
                '${parameter.number} · ${parameter.name} · ${parameter.values.single.display} ${parameter.unit}',
              ),
          const Divider(height: 32),
        ],
        Text('스텝 응답 시뮬레이션', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 8),
        const Text('정규화된 연속시간 2차 모델 · 단위 계단 입력 · 2초 관측 · 정착 밴드 ±2%'),
        const SizedBox(height: 6),
        const Text(
          '모델 입력은 고유주파수와 감쇠비입니다. 마찰·포화·지연을 모델링하지 않으므로 장비 설정이나 운전 조건은 별도 식별이 필요합니다.',
        ),
        const SizedBox(height: 16),
        Text('고유주파수 ${_frequency.toStringAsFixed(1)} Hz'),
        Slider(
          min: 0.5,
          max: 20,
          divisions: 195,
          value: _frequency,
          label: '${_frequency.toStringAsFixed(1)} Hz',
          onChanged: (value) => setState(() {
            _frequency = value;
            _candidate = _simulate(_frequency, _damping);
          }),
        ),
        Text('감쇠비 ${_damping.toStringAsFixed(2)}'),
        Slider(
          min: 0.05,
          max: 2,
          divisions: 195,
          value: _damping,
          label: _damping.toStringAsFixed(2),
          onChanged: (value) => setState(() {
            _damping = value;
            _candidate = _simulate(_frequency, _damping);
          }),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () => setState(() {
              _reference = _candidate;
              _referenceFrequency = _frequency;
              _referenceDamping = _damping;
            }),
            icon: const Icon(Icons.push_pin_outlined),
            label: const Text('현재 응답을 기준으로 지정'),
          ),
        ),
        const SizedBox(height: 10),
        _ChartCard(
          title: '기준과 후보 응답',
          chart: SignalChart(
            series: [
              (
                color: colors.tertiary,
                points: [
                  for (final s in _reference.samples) Offset(s.time, s.value),
                ],
              ),
              (
                color: colors.primary,
                points: [
                  for (final s in _candidate.samples) Offset(s.time, s.value),
                ],
              ),
            ],
            xUnit: 's',
            label: '기준과 후보의 정규화된 스텝 응답',
          ),
          note: '응답 진폭은 목표값 1로 정규화했습니다. 정착시간은 2 ms 간격의 표본으로 추정합니다.',
        ),
        const SizedBox(height: 8),
        Text(
          '기준 · ${_referenceFrequency.toStringAsFixed(1)} Hz · '
          '${_referenceDamping.toStringAsFixed(2)} · ${result(_reference)}',
          style: TextStyle(color: colors.tertiary),
        ),
        Text(
          '후보 · ${result(_candidate)}',
          style: TextStyle(color: colors.primary),
        ),
      ],
    );
  }

  Widget _measuredTracking(TraceCapture capture) {
    final recording = capture.recording;
    final feedback = recording.channels[usbFeedbackSpeed]!;
    final reference = recording.channels[usbReferenceSpeed]!;
    var squaredError = 0.0;
    var peakError = 0.0;
    for (var i = 0; i < reference.length; i++) {
      final error = (reference[i] - feedback[i]).abs();
      squaredError += error * error;
      peakError = math.max(peakError, error);
    }
    final rms = math.sqrt(squaredError / reference.length);
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ChartCard(
          title: '실측 속도 추종 · ${capture.name}',
          chart: SignalChart(
            series: [
              (
                color: colors.tertiary,
                points: [
                  for (var i = 0; i < reference.length; i++)
                    Offset(recording.seconds[i], reference[i]),
                ],
              ),
              (
                color: colors.primary,
                points: [
                  for (var i = 0; i < feedback.length; i++)
                    Offset(recording.seconds[i], feedback[i]),
                ],
              ),
            ],
            xUnit: 's',
            label: '실측 속도 지령과 피드백 원본값',
          ),
          note: '지령(보라) · 피드백(파랑) · 원본값',
        ),
        Text(
          'RMS 오차 ${rms.toStringAsFixed(2)} · 최대 오차 ${peakError.toStringAsFixed(2)}',
        ),
        if (reference.every((value) => value == reference.first))
          const Text('지령이 일정한 기록입니다.'),
        const Divider(height: 32),
      ],
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({required this.title, required this.chart, this.note});

  final String title;
  final SignalChart chart;
  final String? note;

  @override
  Widget build(BuildContext context) => Card.outlined(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          chart,
          if (note case final note?) Text(note),
        ],
      ),
    ),
  );
}
