import 'dart:math' as math;

typedef ResponseSample = ({double time, double value});

class StepResponse {
  const StepResponse(this.samples, this.overshootPercent, this.settlingSeconds);

  final List<ResponseSample> samples;
  final double overshootPercent;
  final double? settlingSeconds;
}

/// Normalized unit step of a continuous second-order system with unity DC gain.
StepResponse simulateStepResponse({
  required double naturalFrequencyHz,
  required double damping,
  double duration = 2,
}) {
  if (!naturalFrequencyHz.isFinite ||
      naturalFrequencyHz < 0.5 ||
      naturalFrequencyHz > 20 ||
      !damping.isFinite ||
      damping < 0.05 ||
      damping > 2 ||
      !duration.isFinite ||
      duration < 0.25 ||
      duration > 10) {
    throw ArgumentError(
      'Frequency, damping or duration outside the simulator range.',
    );
  }

  final omega = 2 * math.pi * naturalFrequencyHz;
  double evaluate(double t) {
    final x = omega * t;
    final delta = 1 - damping * damping;
    if (delta.abs() < 1e-10) return 1 - math.exp(-x) * (1 + x);
    if (delta > 0) {
      final b = math.sqrt(delta);
      return 1 -
          math.exp(-damping * x) *
              (math.cos(b * x) + damping / b * math.sin(b * x));
    }
    final b = math.sqrt(-delta);
    final slow = -1 / (damping + b);
    final fast = -damping - b;
    return 1 -
        (fast * math.exp(slow * x) - slow * math.exp(fast * x)) / (fast - slow);
  }

  final overshoot = damping < 1
      ? 100 * math.exp(-damping * math.pi / math.sqrt(1 - damping * damping))
      : 0.0;
  const count = 1001;
  final samples = <ResponseSample>[];
  var lastOutside = -1;
  for (var i = 0; i < count; i++) {
    final t = duration * i / (count - 1);
    final value = evaluate(t);
    if ((value - 1).abs() > 0.02) lastOutside = i;
    samples.add((time: t, value: value));
  }
  // An underdamped response can leave the band again after the plotted interval.
  final nextExtremum = damping < 1
      ? (duration * omega * math.sqrt(1 - damping * damping) / math.pi)
                .floor() +
            1
      : null;
  final canLeaveAgain =
      nextExtremum != null && math.pow(overshoot / 100, nextExtremum) > 0.02;
  final settled = lastOutside < count - 1 && !canLeaveAgain
      ? samples[lastOutside + 1].time
      : null;
  return StepResponse(List.unmodifiable(samples), overshoot, settled);
}
