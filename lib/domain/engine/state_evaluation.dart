import '../../core/constants.dart';
import 'evidence.dart';

/// StateEngine 的最终输出。
///
/// quadrant 是给用户看的状态，evidence 则保留“为什么这样判断”的全部依据。
class StateEvaluation {
  const StateEvaluation({
    required this.quadrant,
    required this.investment,
    required this.depletion,
    required this.confidence,
    required this.investmentThreshold,
    required this.depletionThreshold,
    required this.evidence,
    this.ambiguityReason,
  });

  final Quadrant quadrant;
  final double investment;
  final double depletion;
  final double confidence;
  final double investmentThreshold;
  final double depletionThreshold;
  final Evidence evidence;
  final AmbiguityReason? ambiguityReason;

  bool get isHighInvestment => investment >= investmentThreshold;
  bool get isHighDepletion => depletion >= depletionThreshold;

  /// 模糊状态必须带可读原因，不能只显示“模糊”两个字。
  String? get ambiguityText => ambiguityReason?.label;

  /// 用户纠正后复制一份新结果，同时允许显式清除模糊原因。
  StateEvaluation copyWith({
    Quadrant? quadrant,
    double? investment,
    double? depletion,
    double? confidence,
    double? investmentThreshold,
    double? depletionThreshold,
    Evidence? evidence,
    AmbiguityReason? ambiguityReason,
    bool clearAmbiguityReason = false,
  }) {
    return StateEvaluation(
      quadrant: quadrant ?? this.quadrant,
      investment: investment ?? this.investment,
      depletion: depletion ?? this.depletion,
      confidence: confidence ?? this.confidence,
      investmentThreshold: investmentThreshold ?? this.investmentThreshold,
      depletionThreshold: depletionThreshold ?? this.depletionThreshold,
      evidence: evidence ?? this.evidence,
      ambiguityReason: clearAmbiguityReason
          ? null
          : ambiguityReason ?? this.ambiguityReason,
    );
  }

  Map<String, Object?> toJson() {
    return {
      'quadrant': quadrant.name,
      'investment': investment,
      'depletion': depletion,
      'confidence': confidence,
      'investmentThreshold': investmentThreshold,
      'depletionThreshold': depletionThreshold,
      'ambiguityReason': ambiguityReason?.name,
      'evidence': evidence.toJson(),
    };
  }
}
