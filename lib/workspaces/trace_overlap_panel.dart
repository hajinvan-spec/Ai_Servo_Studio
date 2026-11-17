import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../engineering/trace_overlap.dart';
import 'signal_chart.dart';

class TraceOverlapPanel extends StatefulWidget {
  const TraceOverlapPanel({super.key, required this.captures});

  final List<TraceCapture> captures;

  @override
  State<TraceOverlapPanel> createState() => _TraceOverlapPanelState();
}

class _TraceOverlapPanelState extends State<TraceOverlapPanel> {
  static const _palette = [
    Colors.lightGreenAccent,
    Colors.cyanAccent,
    Colors.yellow,
    Colors.pinkAccent,
    Colors.orange,
    Colors.purpleAccent,
    Colors.blueAccent,
    Colors.white,
    Colors.redAccent,
    Colors.tealAccent,
  ];
  List<OverlapChannel> _channels = const [];
  List<OverlapSeries> _series = const [];
  List<({Color color, List<Offset> points})> _curves = const [];
  String? _channel;
  bool _loading = false;
  String? _error;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    _updateCaptures();
  }

  @override
  void didUpdateWidget(covariant TraceOverlapPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.captures, widget.captures)) _updateCaptures();
  }

  void _updateCaptures() {
    _revision++;
    _channels = overlapChannels(widget.captures);
    _series = const [];
    _curves = const [];
    _loading = false;
    _error = null;
    if (widget.captures.length < 2 || _channels.isEmpty) return;
    final channel =
        _channels.where((item) => item.label == _channel).firstOrNull ??
        _channels.first;
    _load(channel);
  }

  Future<void> _load(OverlapChannel channel) async {
    final revision = ++_revision;
    setState(() {
      _channel = channel.label;
      _error = null;
      _loading = true;
    });
    try {
      final series = await compute(buildTraceOverlap, (
        captures: widget.captures,
        channel: channel,
      ));
      if (!mounted || revision != _revision) return;
      setState(() {
        _series = series;
        _curves = [
          for (final (i, curve) in series.indexed)
            (
              color: _palette[i],
              points: [
                for (final point in curve.points)
                  Offset(point.timeMs, point.value),
              ],
            ),
        ];
        _loading = false;
      });
    } catch (_) {
      if (!mounted || revision != _revision) return;
      setState(() {
        _loading = false;
        _series = const [];
        _curves = const [];
        _error = 'Could not compare the selected records.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.captures.length < 2 || _channels.isEmpty) {
      return Center(
        child: Text(
          widget.captures.length < 2
              ? 'Select at least two records in History.'
              : 'The selected records have no unambiguous channel with matching units.',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white70),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: DropdownButton<String>(
            value: _channel,
            isExpanded: true,
            dropdownColor: const Color(0xFF383838),
            style: const TextStyle(color: Colors.white, fontSize: 12),
            items: [
              for (final channel in _channels)
                DropdownMenuItem(
                  value: channel.label,
                  child: Text(
                    'Channel: ${channel.label}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (value) {
              if (value != null) {
                _load(_channels.firstWhere((item) => item.label == value));
              }
            },
          ),
        ),
        if (_loading)
          const Expanded(child: Center(child: CircularProgressIndicator()))
        else if (_error case final message?)
          Expanded(
            child: Center(
              child: Text(
                message,
                style: const TextStyle(color: Colors.white70),
              ),
            ),
          )
        else ...[
          Expanded(
            child: SignalChart(
              series: _curves,
              xUnit: 'ms',
              label: 'Overlap Graph',
              dark: true,
              height: double.infinity,
            ),
          ),
          SizedBox(
            height: 50,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              children: [
                for (final (i, item) in _series.indexed)
                  Padding(
                    padding: const EdgeInsets.only(right: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${i == 0 ? 'Reference · ' : ''}${item.name}',
                          style: TextStyle(color: _palette[i], fontSize: 11),
                        ),
                        Text(
                          'RMS ${item.rms.toStringAsPrecision(4)}   P-P ${item.peakToPeak.toStringAsPrecision(4)}',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
