import '../../core/constants.dart';

/// 心流指纹是否允许开始推理的门槛结果。
class FingerprintGateResult {
  const FingerprintGateResult({
    required this.canInfer,
    required this.sampleCount,
    required this.coveredDays,
  });

  final bool canInfer;
  final int sampleCount;
  final int coveredDays;

  int get requiredSamples => minimumFingerprintSamples;
  int get requiredDays => minimumFingerprintDays;

  /// 距离最低样本数还差多少条，已经达标时返回0。
  int get remainingSamples {
    final remaining = minimumFingerprintSamples - sampleCount;
    return remaining > 0 ? remaining : 0;
  }

  /// 距离最低覆盖天数还差多少天，已经达标时返回0。
  int get remainingDays {
    final remaining = minimumFingerprintDays - coveredDays;
    return remaining > 0 ? remaining : 0;
  }

  /// 把“为什么还不能输出指纹”转换成可直接展示的原因。
  String get reason {
    if (canInfer) {
      return '已达到本地心流指纹推理门槛';
    }
    if (remainingSamples > 0 && remainingDays > 0) {
      return '样本数量和覆盖天数均不足';
    }
    if (remainingSamples > 0) {
      return '样本数量不足';
    }
    return '覆盖天数不足';
  }
}

/// 判断本地片段是否达到心流指纹推理门槛。
///
/// 这里只负责检查数量和跨度，不训练模型、不读取数据库，也不生成界面文案。
class FingerprintGate {
  const FingerprintGate();

  FingerprintGateResult check({
    required int sampleCount,
    required int coveredDays,
  }) {
    final safeSamples = sampleCount < 0 ? 0 : sampleCount;
    final safeDays = coveredDays < 0 ? 0 : coveredDays;

    return FingerprintGateResult(
      canInfer:
          safeSamples >= minimumFingerprintSamples &&
          safeDays >= minimumFingerprintDays,
      sampleCount: safeSamples,
      coveredDays: safeDays,
    );
  }
}

// 总结：这个文件只回答一个问题——“当前学习片段是否已经足够开始心流指纹推理”。
// 必须同时达到20条样本和14天跨度，未达标时返回还缺多少。
