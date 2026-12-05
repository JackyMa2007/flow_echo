import '../../core/constants.dart';
import '../engine/state_evaluation.dart';

/// 一次打扰机会成本计算结果。
class InterruptEvaluation {
  const InterruptEvaluation({
    required this.cost,
    required this.value,
    required this.shouldInterrupt,
    required this.reason,
  });

  final double cost;
  final double value;
  final bool shouldInterrupt;
  final String reason;
}

/// 4.4.1：根据投入、连续时长、恢复成本和场景敏感度计算打扰代价。
class InterruptCostEngine {
  const InterruptCostEngine();

  InterruptEvaluation evaluate({
    required StateEvaluation state,
    required Duration continuousDuration,
    required Duration historicalRecoveryMedian,
    required SceneType scene,
    required double urgency,
    required double relevance,
    required double userPermission,
  }) {
    final continuity = _clamp(
      continuousDuration.inSeconds / 60 / sustainedLoadMinutes,
    );
    final recoveryCost = _clamp(
      historicalRecoveryMedian.inSeconds / 60 / interruptRecoveryMedianMinutes,
    );
    final sceneSensitivity = switch (scene) {
      SceneType.study || SceneType.classSession => 1.0,
      SceneType.rest => 0.4,
      SceneType.entertainment => 0.7,
    };

    final cost = _clamp(
      interruptInvestmentWeight * state.investment +
          interruptContinuityWeight * continuity +
          interruptRecoveryWeight * recoveryCost +
          interruptSceneWeight * sceneSensitivity,
    );
    final value = _clamp(
      interruptUrgencyWeight * _clamp(urgency) +
          interruptRelevanceWeight * _clamp(relevance) +
          interruptPermissionWeight * _clamp(userPermission),
    );
    final shouldInterrupt = value > cost;
    return InterruptEvaluation(
      cost: cost,
      value: value,
      shouldInterrupt: shouldInterrupt,
      reason: shouldInterrupt ? '信息价值高于打扰代价' : '当前投入或场景敏感度较高，保持静默',
    );
  }

  double _clamp(double value) => value.clamp(0.0, 1.0).toDouble();
}


///代码完成了 “是否值得打扰”的单次代价-价值评估，
///是调度系统里决定 L0/L1/L2 触发与否的核心决策组件之一。