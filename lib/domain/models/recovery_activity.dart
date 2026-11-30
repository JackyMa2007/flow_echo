import '../../core/constants.dart';

/// 一个可选的微恢复活动。
class RecoveryActivity {
  const RecoveryActivity({
    required this.id,
    required this.name,
    required this.scenes,
    required this.expectedMinutes,
    required this.baseRecoveryScore,
    required this.channel,
  });

  final String id;
  final String name;
  final Set<SceneType> scenes;
  final String expectedMinutes;
  final int baseRecoveryScore;
  final String channel;

  /// 从本地JSON配置中还原活动，不包含任何联网数据。
  factory RecoveryActivity.fromJson(Map<String, Object?> json) {
    final sceneValues = (json['scene']! as List)
        .map((value) => SceneType.values.byName(value as String))
        .toSet();
    return RecoveryActivity(
      id: json['id']! as String,
      name: json['name']! as String,
      scenes: sceneValues,
      expectedMinutes: json['expectedMinutes']! as String,
      baseRecoveryScore: (json['baseRecoveryScore']! as num).toInt(),
      channel: json['channel']! as String,
    );
  }
}

/// 某个恢复活动在当前设备上的历史成功/失败次数。
class RecoveryActivityStats {
  const RecoveryActivityStats({this.successCount = 0, this.failureCount = 0});

  final int successCount;
  final int failureCount;
}

/// 最终只返回一个最值得尝试的恢复活动。
class RecoveryRecommendation {
  const RecoveryRecommendation({
    required this.activity,
    required this.gainScore,
    required this.successCount,
    required this.failureCount,
    required this.reasonText,
  });

  final RecoveryActivity activity;
  final double gainScore;
  final int successCount;
  final int failureCount;
  final String reasonText;
}

// 总结：这个文件定义恢复活动配置、历史成功失败统计和唯一推荐结果。
