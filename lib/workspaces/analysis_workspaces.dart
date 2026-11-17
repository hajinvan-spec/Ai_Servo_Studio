import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../engineering/sigmawin_trace.dart';
import '../engineering/step_response.dart';
import '../engineering/trace_analysis.dart';
import '../studio_files.dart';
import 'signal_chart.dart';
import 'trace_mapping_dialog.dart';

class TraceWorkspace extends StatefulWidget {
  const TraceWorkspace({super.key});

  @override
  State<TraceWorkspace> createState() => _TraceWorkspaceState();
}

class _TraceWorkspaceState extends State<TraceWorkspace> {
  TraceRecording? _recording;
  String? _source;
  String? _channel;
  TraceAnalysis? _analysis;
  List<Offset> _wave = const [];
  List<Offset> _spectrum = const [];
  String? _error;
  bool _busy = false;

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
      if (mounted) setState(() => _error = '트레이스를 읽거나 분석할 수 없습니다.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open() async => _run(() async {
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
    final native = await compute(parseSigmaWinTrace, table);
    if (!mounted) return;
    if (native != null) {
      await _showChannel(native, native.channels.keys.first, file.name);
      return;
    }
    final mapping =
        table.portableMapping ??
        await showDialog<TraceCsvMapping>(
          context: context,
          builder: (context) => TraceMappingDialog(table: table),
        );
    if (!mounted || mapping == null) return;
    final recording = await compute(mapTraceCsv, (
      table: table,
      mapping: mapping,
    ));
    await _showChannel(recording, recording.channels.keys.first, file.name);
  });

  Future<void> _showChannel(
    TraceRecording recording,
    String channel,
    String file,
  ) async {
    final samples = recording.channels[channel]!;
    final analysis = await compute(_measureChannel, (
      samples: samples,
      sampleRateHz: recording.sampleRateHz,
    ));
    if (!mounted) return;
    setState(() {
      _source = file;
      _recording = recording;
      _channel = channel;
      _analysis = analysis;
      _wave = [
        for (var i = 0; i < samples.length; i++)
          Offset(recording.seconds[i], samples[i]),
      ];
      _spectrum = [
        for (final bin in analysis.spectrum)
          Offset(bin.frequencyHz, bin.amplitude),
      ];
    });
  }

  @override
  Widget build(BuildContext context) {
    final recording = _recording;
    final analysis = _analysis;
    final colors = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text('트레이스 분석', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilledButton.icon(
              onPressed: _busy ? null : _open,
              icon: const Icon(Icons.file_open_outlined),
              label: const Text('트레이스 파일 열기'),
            ),
            if (_source case final source?) Text(source),
          ],
        ),
        if (_busy) const LinearProgressIndicator(),
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(error, style: TextStyle(color: colors.error)),
          ),
        if (recording == null || analysis == null)
          const Padding(
            padding: EdgeInsets.only(top: 18),
            child: Text(
              'SigmaWin+ 트레이스 CSV와 단일 축 STD를 읽습니다. 기타 UTF-8 CSV는 시간 열·단위·측정 채널을 지정할 수 있습니다.',
            ),
          )
        else ...[
          const SizedBox(height: 12),
          DropdownButton<String>(
            isExpanded: true,
            value: _channel,
            items: [
              for (final name in recording.channels.keys)
                DropdownMenuItem(
                  value: name,
                  child: Text(name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: _busy
                ? null
                : (name) {
                    if (name != null) {
                      _run(() => _showChannel(recording, name, _source!));
                    }
                  },
          ),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _Metric('샘플링', '${_number(recording.sampleRateHz)} Hz'),
              _Metric('평균', _number(analysis.mean)),
              _Metric('RMS', _number(analysis.rms)),
              _Metric('P-P', _number(analysis.peakToPeak)),
              _Metric(
                '최대 성분',
                analysis.dominant == null
                    ? '—'
                    : '${_number(analysis.dominant!.frequencyHz)} Hz',
              ),
            ],
          ),
          const SizedBox(height: 12),
          _ChartCard(
            title: '측정 파형',
            chart: SignalChart(
              series: [(color: colors.primary, points: _wave)],
              xUnit: 's',
              label: '측정 파형',
            ),
          ),
          const SizedBox(height: 10),
          _ChartCard(
            title: 'FFT 진폭 스펙트럼',
            chart: SignalChart(
              series: [(color: colors.tertiary, points: _spectrum)],
              xUnit: 'Hz',
              label: 'FFT 진폭 스펙트럼',
            ),
            note:
                '처음 ${analysis.fftSamples}개 / 전체 ${recording.seconds.length}개 샘플 · '
                '평균 제거 · Hann 창 · 주파수 간격 ${_number(recording.sampleRateHz / analysis.fftSamples)} Hz. '
                '최대 성분의 원인을 판단하려면 추가 측정이 필요합니다.',
          ),
        ],
      ],
    );
  }
}

TraceAnalysis _measureChannel(
  ({List<double> samples, double sampleRateHz}) input,
) => analyzeTraceChannel(input.samples, input.sampleRateHz);

String _number(double value) => value.toStringAsPrecision(4);

class SimulationWorkspace extends StatefulWidget {
  const SimulationWorkspace({super.key});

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
}

class _Metric extends StatelessWidget {
  const _Metric(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Chip(label: Text('$label  $value'));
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
