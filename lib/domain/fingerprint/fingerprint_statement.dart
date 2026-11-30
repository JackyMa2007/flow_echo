import 'fingerprint_gate.dart';

/// 指纹页使用的完整报告，包含门槛、概率和带样本数的陈述。
class FingerprintReport {
  const FingerprintReport({
    required this.gate,
    this.probability,
    this.statement,
    this.counterExampleCount = 0,
  });

  final FingerprintGateResult gate;
  final double? probability;
  final String? statement;
  final int counterExampleCount;
}

/// 把模型概率转换成可解释陈述，并强制附加支持样本数和反例数。
class FingerprintStatement {
  const FingerprintStatement();

  String build({
    required double probability,
    required int sampleCount,
    required int counterExampleCount,
  }) {
    final percent = (probability * 100).round();
    final tendency = probability >= 0.65
        ? '较稳定地进入顺流'
        : probability >= 0.45
        ? '有一定顺流倾向，但规律还不算突出'
        : '目前不太容易进入顺流';
    return '根据最近的学习片段，$tendency，模型概率约 $percent%。'
        '支持样本数：$sampleCount 条，其中反例 $counterExampleCount 条。';
  }
}

// 总结：这个文件把模型概率变成用户能读懂的陈述，并确保每条陈述都附带样本数与反例数。
