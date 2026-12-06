import 'package:flow_echo/core/constants.dart';
import 'package:flow_echo/domain/engine/feature_extractor.dart';
import 'package:flow_echo/domain/engine/state_engine.dart';
import 'package:flow_echo/domain/models/baseline_state.dart';
import 'package:flow_echo/simulation/demo_sensor_simulator.dart';
import 'package:flow_echo/simulation/simulation_scenario.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('五种演示剧本都能快速进入目标象限', () {
    final now = DateTime(2026, 12, 6, 10);
    final baseline = BaselineState.initial(now);
    const extractor = FeatureExtractor();
    const engine = StateEngine();
    const expected = {
      SimulationScenario.flow: Quadrant.flow,
      SimulationScenario.challenge: Quadrant.challenge,
      SimulationScenario.idle: Quadrant.idle,
      SimulationScenario.struggle: Quadrant.struggle,
      SimulationScenario.fuzzy: Quadrant.fuzzy,
    };

    for (final entry in expected.entries) {
      final simulator = DemoSensorSimulator(
        scenario: entry.key,
        baseline: baseline,
        clock: () => now,
      );
      final windows = [
        for (var index = 0; index < 12; index++)
          simulator.next(
            now: now.add(Duration(seconds: sampleWindowSeconds * index)),
          ),
      ];
      final evidence = extractor.extract(
        windows: windows,
        baseline: baseline,
        scene: SceneType.study,
        now: windows.last.capturedAt,
      );
      final evaluation = engine.evaluate(
        evidence: evidence,
        baseline: baseline,
      );

      expect(
        evaluation.quadrant,
        entry.value,
        reason:
            '${entry.key.label}: quadrant=${evaluation.quadrant.label}, '
            'investment=${evaluation.investment.toStringAsFixed(3)}, '
            'depletion=${evaluation.depletion.toStringAsFixed(3)}, '
            'confidence=${evaluation.confidence.toStringAsFixed(3)}, '
            'ambiguity=${evaluation.ambiguityReason?.name}',
      );
    }
  });
}

// 总结：测试确保五个演示剧本在 12 个初始窗口内进入各自目标状态。
