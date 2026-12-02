import 'dart:math' as math;

import '../../core/constants.dart';
import '../models/scene_session.dart';
import '../models/state_snapshot.dart';
import '../models/study_segment.dart';

/// 把一次已经结束的场景会话切成 20 分钟学习片段。
///
/// 这个类是纯 Dart 逻辑：
/// 不访问 SQLite，不依赖 Flutter，也不直接展示页面。
class Segmenter {
  const Segmenter();

  List<StudySegment> buildSegments({
    required SceneSession session,
    required List<StateSnapshot> snapshots,
  }) {
    final endedAt = session.endedAt;
    if (endedAt == null) {
      return const <StudySegment>[];
    }

    final totalMinutes = endedAt.difference(session.startedAt).inMinutes;
    final segmentCount = totalMinutes ~/ segmentMinutes;

    if (segmentCount <= 0) {
      return const <StudySegment>[];
    }

    return List<StudySegment>.generate(segmentCount, (index) {
      final startedAt = session.startedAt.add(
        Duration(minutes: index * segmentMinutes),
      );
      final segmentEndedAt = startedAt.add(
        const Duration(minutes: segmentMinutes),
      );
      final segmentSnapshots = snapshots
          .where((snapshot) {
            return !snapshot.calculatedAt.isBefore(startedAt) &&
                snapshot.calculatedAt.isBefore(segmentEndedAt);
          })
          .toList(growable: false);

      return StudySegment(
        // 使用确定性 ID，重复结算时不会生成内容相同的随机记录。
        id: '${session.id}-segment-$index',
        sceneSessionId: session.id,
        startedAt: startedAt,
        endedAt: segmentEndedAt,
        scene: session.scene,
        sampleWeight: 1,
        label: _labelFor(segmentSnapshots),
        features: _featuresFor(
          session: session,
          startedAt: startedAt,
          snapshots: segmentSnapshots,
        ),
        includedInTraining: session.scene.participatesInTraining,
      );
    });
  }

  /// 片段内至少 10 分钟顺流才标为 flow；
  /// 至少 10 分钟攻坚才标为 challenge；
  /// 两类证据冲突或都不足时标为 ambiguous。
  String _labelFor(List<StateSnapshot> snapshots) {
    var flowMinutes = 0.0;
    var challengeMinutes = 0.0;
    final minutesPerWindow = sampleWindowSeconds / 60;

    for (final snapshot in snapshots) {
      switch (snapshot.quadrant) {
        case Quadrant.flow:
          flowMinutes += minutesPerWindow;
        case Quadrant.challenge:
          challengeMinutes += minutesPerWindow;
        case Quadrant.idle:
        case Quadrant.struggle:
        case Quadrant.fuzzy:
          break;
      }
    }

    if (flowMinutes >= 10 && challengeMinutes >= 10) {
      return 'ambiguous';
    }
    if (flowMinutes >= 10) {
      return 'flow';
    }
    if (challengeMinutes >= 10) {
      return 'challenge';
    }
    return 'ambiguous';
  }

  /// 第一版先写入少量可以稳定获得的特征。
  /// 后续再补充前置行为、独处、噪音和任务类型。
  Map<String, Object?> _featuresFor({
    required SceneSession session,
    required DateTime startedAt,
    required List<StateSnapshot> snapshots,
  }) {
    final hour = startedAt.hour.toDouble();
    final angle = 2 * math.pi * hour / 24;
    final quadrantCounts = <Quadrant, int>{
      for (final quadrant in Quadrant.values) quadrant: 0,
    };
    for (final snapshot in snapshots) {
      quadrantCounts[snapshot.quadrant] =
          (quadrantCounts[snapshot.quadrant] ?? 0) + 1;
    }
    final dominant = quadrantCounts.entries.reduce(
      (best, item) => item.value > best.value ? item : best,
    );

    return {
      'startHour': hour,
      'timeSin': math.sin(angle),
      'timeCos': math.cos(angle),
      'scene': session.scene.name,
      'durationMinutes': segmentMinutes,
      'hasSmallGoal': false,
      'walkedBefore': false,
      'coffeeBefore': false,
      'musicBefore': false,
      'alone': false,
      'lowFrequencyNoise': false,
      'taskType': 'unknown',
      // 指纹特征不使用额外字段；周回顾读取这些字段统计各象限片段数。
      'dominantQuadrant': dominant.value == 0
          ? Quadrant.fuzzy.name
          : dominant.key.name,
      'quadrantSnapshotCounts': {
        for (final entry in quadrantCounts.entries) entry.key.name: entry.value,
      },
    };
  }
}
