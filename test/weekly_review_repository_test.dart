import 'package:flow_echo/core/constants.dart';
import 'package:flow_echo/data/db/app_database.dart';
import 'package:flow_echo/data/repositories/segment_repository.dart';
import 'package:flow_echo/data/repositories/state_repository.dart';
import 'package:flow_echo/data/repositories/weekly_review_repository.dart';
import 'package:flow_echo/domain/models/state_snapshot.dart';
import 'package:flow_echo/domain/models/study_segment.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;
  late WeeklyReviewRepository repository;
  final now = DateTime(2026, 12, 2, 12);

  setUp(() {
    database = AppDatabase(
      factory: databaseFactoryFfi,
      pathOverride: inMemoryDatabasePath,
    );
    repository = WeeklyReviewRepository(database);
  });

  tearDown(() => database.close());

  test('聚合三天数据、三条结论和“仅统计 3 天”提示', () async {
    final stateRepository = StateRepository(database);
    final segmentRepository = SegmentRepository(database);
    final db = await database.database;
    final quadrants = [Quadrant.flow, Quadrant.challenge, Quadrant.idle];

    for (var index = 0; index < 3; index++) {
      final day = now.subtract(Duration(days: 2 - index));
      final calculatedAt = DateTime(day.year, day.month, day.day, 10, 30);
      await stateRepository.insertSnapshot(
        StateSnapshot(
          id: 'snapshot-$index',
          sceneSessionId: 'session-$index',
          calculatedAt: calculatedAt,
          investment: 0.7,
          depletion: 0.4,
          confidence: 0.8,
          quadrant: quadrants[index],
          evidence: const {'sampleCount': 12},
          templateText: quadrants[index].label,
          displayText: quadrants[index].label,
        ),
      );
      await db.insert('scene_session', {
        'id': 'session-$index',
        'scene': SceneType.study.name,
        'started_at': DateTime(
          day.year,
          day.month,
          day.day,
          9,
        ).millisecondsSinceEpoch,
        'ended_at': DateTime(
          day.year,
          day.month,
          day.day,
          9,
          30,
        ).millisecondsSinceEpoch,
        'end_reason': SceneEndReason.manualStop.value,
      });
      await segmentRepository.insertSegments([
        StudySegment(
          id: 'segment-$index',
          sceneSessionId: 'session-$index',
          startedAt: DateTime(day.year, day.month, day.day, 9),
          endedAt: DateTime(day.year, day.month, day.day, 9, 20),
          scene: SceneType.study,
          features: {'dominantQuadrant': quadrants[index].name},
        ),
      ]);
    }

    await db.insert('recovery_attempt', {
      'id': 'recovery-1',
      'activity_id': 'stand_stretch_1m',
      'started_at': DateTime(2026, 12, 1, 20).millisecondsSinceEpoch,
      'completed_at': DateTime(2026, 12, 1, 20, 2).millisecondsSinceEpoch,
      'before_score': 20,
      'after_score': 40,
      'succeeded': 1,
    });

    final review = await repository.buildWeeklyReview(
      now,
      recoveryActivityNames: const {'stand_stretch_1m': '起身拉伸'},
    );

    expect(review.dataDayCount, 3);
    expect(review.totalStudyMinutes, 90);
    expect(review.segmentCounts[Quadrant.flow], 1);
    expect(review.segmentCounts[Quadrant.challenge], 1);
    expect(review.segmentCounts[Quadrant.idle], 1);
    expect(review.conclusions, hasLength(3));
    expect(review.conclusions.last, contains('起身拉伸'));
    expect(review.microAction, startsWith('微尝试：'));
    expect(review.coverageMessage, '当前仅统计 3 天数据，结论会随样本增加而变化。');
  });
}

// 总结：这组测试验证周回顾同时聚合覆盖天数、学习时长、片段象限、
// 最佳恢复活动、三条结论和不足 7 天时的明确提示。
