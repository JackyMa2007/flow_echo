import 'package:flow_echo/core/constants.dart';
import 'package:flow_echo/domain/models/recovery_activity.dart';
import 'package:flow_echo/domain/recommendation/recovery_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const engine = RecoveryEngine();

  const stretch = RecoveryActivity(
    id: 'stretch',
    name: '起身拉伸',
    scenes: {SceneType.study, SceneType.classSession},
    expectedMinutes: '1-3',
    baseRecoveryScore: 35,
    channel: 'body',
  );
  const rest = RecoveryActivity(
    id: 'rest-eyes',
    name: '闭眼休息',
    scenes: {SceneType.rest},
    expectedMinutes: '2-3',
    baseRecoveryScore: 30,
    channel: 'visual',
  );
  const studyRest = RecoveryActivity(
    id: 'study-rest',
    name: '学习区闭眼休息',
    scenes: {SceneType.study},
    expectedMinutes: '2',
    baseRecoveryScore: 20,
    channel: 'visual',
  );

  test('恢复增益按基础分、成功次数和失败次数计算', () {
    expect(
      engine.gainScore(baseRecoveryScore: 35, successCount: 2, failureCount: 1),
      50,
    );
  });

  test('只从当前场景适用的活动里推荐', () {
    final result = engine.recommend(
      scene: SceneType.study,
      activities: [stretch, rest],
    );

    expect(result, isNotNull);
    expect(result!.activity.id, stretch.id);
  });

  test('历史成功率更高的活动排在前面', () {
    final result = engine.recommend(
      scene: SceneType.study,
      activities: [stretch, studyRest],
      stats: const {
        'stretch': RecoveryActivityStats(successCount: 0, failureCount: 1),
        'study-rest': RecoveryActivityStats(successCount: 2, failureCount: 0),
      },
    );

    expect(result, isNotNull);
    expect(result!.reasonText, contains('成功 2 次'));
  });

  test('没有适用活动时返回null', () {
    expect(
      engine.recommend(
        scene: SceneType.entertainment,
        activities: [stretch, rest],
      ),
      isNull,
    );
  });
}

// 总结：测试验证恢复增益公式、场景过滤、历史排序和无匹配活动的情况。
