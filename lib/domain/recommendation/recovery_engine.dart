import '../../core/constants.dart';
import '../models/recovery_activity.dart';

/// 根据场景和历史恢复成功率，从本地活动池中选出增益最高的一个。
class RecoveryEngine {
  const RecoveryEngine();

  RecoveryRecommendation? recommend({
    required SceneType scene,
    required List<RecoveryActivity> activities,
    Map<String, RecoveryActivityStats> stats = const {},
  }) {
    final candidates = activities
        .where((activity) => activity.scenes.contains(scene))
        .toList(growable: false);
    if (candidates.isEmpty) {
      return null;
    }

    RecoveryActivity? best;
    double bestScore = double.negativeInfinity;
    RecoveryActivityStats bestStats = const RecoveryActivityStats();

    for (final activity in candidates) {
      final activityStats = stats[activity.id] ?? const RecoveryActivityStats();
      final score = gainScore(
        baseRecoveryScore: activity.baseRecoveryScore,
        successCount: activityStats.successCount,
        failureCount: activityStats.failureCount,
      );
      if (score > bestScore ||
          (score == bestScore &&
              best != null &&
              activity.id.compareTo(best.id) < 0)) {
        best = activity;
        bestScore = score;
        bestStats = activityStats;
      }
    }

    if (best == null) {
      return null;
    }
    return RecoveryRecommendation(
      activity: best,
      gainScore: bestScore,
      successCount: bestStats.successCount,
      failureCount: bestStats.failureCount,
      reasonText: bestStats.successCount == 0 && bestStats.failureCount == 0
          ? '还没有历史记录，先按基础恢复分推荐。'
          : '历史成功 ${bestStats.successCount} 次、失败 '
                '${bestStats.failureCount} 次，按个人恢复增益排序。',
    );
  }

  /// 恢复增益 = 基础分 + 成功次数×10 - 失败次数×5。
  double gainScore({
    required int baseRecoveryScore,
    required int successCount,
    required int failureCount,
  }) {
    return baseRecoveryScore.toDouble() + successCount * 10 - failureCount * 5;
  }
}

// 总结：这个文件只负责从“当前场景可用活动”中选一个恢复增益最高的微尝试。
