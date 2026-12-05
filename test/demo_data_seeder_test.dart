import 'package:flow_echo/core/constants.dart';
import 'package:flow_echo/data/db/app_database.dart';
import 'package:flow_echo/data/repositories/segment_repository.dart';
import 'package:flow_echo/data/repositories/weekly_review_repository.dart';
import 'package:flow_echo/domain/fingerprint/fingerprint_gate.dart';
import 'package:flow_echo/services/demo_data_seeder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;

  setUp(() {
    database = AppDatabase(
      factory: databaseFactoryFfi,
      pathOverride: inMemoryDatabasePath,
    );
  });

  tearDown(() => database.close());

  test('28 天种子满足指纹门槛、五状态分布和周回顾覆盖', () async {
    final now = DateTime(2026, 12, 4, 12);
    final seeder = DemoDataSeeder(database, clock: () => now);

    final summary = await seeder.seed28Days();
    final stats = await SegmentRepository(database).trainingStats();
    final gate = const FingerprintGate().check(
      sampleCount: stats.validTrainingCount,
      coveredDays: stats.coveredDays,
    );
    final review = await WeeklyReviewRepository(database)
        .buildWeeklyReview(now);
    final db = await database.database;
    final segments = await db.query(
      'study_segment',
      where: 'id LIKE ?',
      whereArgs: ['${DemoDataSeeder.demoPrefix}%'],
    );
    final labels = <String, int>{};
    for (final row in segments) {
      final label = row['label']! as String;
      labels[label] = (labels[label] ?? 0) + 1;
      expect(row['data_source'], 'simulated');
    }

    expect(summary.segmentCount, 28);
    expect(summary.coveredDays, 28);
    expect(stats.validTrainingCount, 28);
    expect(stats.coveredDays, 28);
    expect(gate.canInfer, isTrue);
    expect(review.dataDayCount, 7);
    expect(review.hasFullCoverage, isTrue);
    expect(labels[Quadrant.flow.name], 12);
    expect(labels[Quadrant.challenge.name], 6);
    expect(labels[Quadrant.idle.name], 4);
    expect(labels[Quadrant.struggle.name], 4);
    expect(labels[Quadrant.fuzzy.name], 2);
  });

  test('清理演示数据只删除 demo_ 前缀记录', () async {
    final db = await database.database;
    final seeder = DemoDataSeeder(
      database,
      clock: () => DateTime(2026, 12, 4, 12),
    );
    await seeder.seed28Days();
    await db.insert('scene_session', {
      'id': 'user_session',
      'scene': SceneType.study.name,
      'started_at': 1790000000000,
      'ended_at': 1790001200000,
      'end_reason': SceneEndReason.manualStop.value,
      'data_source': 'sensor',
    });

    await seeder.clearDemoData();

    final remainingSegments = await db.query(
      'study_segment',
      where: 'id LIKE ?',
      whereArgs: ['${DemoDataSeeder.demoPrefix}%'],
    );
    final remainingSessions = await db.query(
      'scene_session',
      where: 'id = ?',
      whereArgs: ['user_session'],
    );
    expect(remainingSegments, isEmpty);
    expect(remainingSessions, hasLength(1));
  });
}

// 总结：测试验证 28 天种子可解除指纹观察状态、覆盖完整 7 天回顾，
// 并确保清理动作不会误删用户自己的普通场景记录。
