import 'package:flow_echo/core/constants.dart';
import 'package:flow_echo/domain/fingerprint/fingerprint_feature_builder.dart';
import 'package:flow_echo/domain/fingerprint/fingerprint_statement.dart';
import 'package:flow_echo/domain/models/study_segment.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 11, 30, 20);

  StudySegment segment({
    required String id,
    required SceneType scene,
    required String label,
    required String taskType,
  }) {
    return StudySegment(
      id: id,
      sceneSessionId: 'session',
      startedAt: now,
      endedAt: now.add(const Duration(minutes: 20)),
      scene: scene,
      label: label,
      features: {
        'timeSin': 0.8,
        'timeCos': -0.6,
        'durationMinutes': 20,
        'hasSmallGoal': true,
        'walkedBefore': false,
        'coffeeBefore': true,
        'musicBefore': false,
        'alone': true,
        'lowFrequencyNoise': true,
        'taskType': taskType,
      },
    );
  }

  test('片段特征会被整理成固定12维模型输入', () {
    final features = const FingerprintFeatureBuilder().build([
      segment(
        id: 'one',
        scene: SceneType.study,
        label: 'flow',
        taskType: 'practice',
      ),
    ]);

    expect(features, hasLength(12));
    expect(features[2], 1);
    expect(features[5], 1);
    expect(features[11], 0.25);
  });

  test('指纹陈述必须包含支持样本数和反例数', () {
    final statement = const FingerprintStatement().build(
      probability: 0.72,
      sampleCount: 24,
      counterExampleCount: 7,
    );

    expect(statement, contains('支持样本数：24 条'));
    expect(statement, contains('反例 7 条'));
    expect(statement, contains('72%'));
  });
}

// 总结：测试确认片段能转换成固定12维输入，且所有指纹陈述都附带样本数与反例数。
