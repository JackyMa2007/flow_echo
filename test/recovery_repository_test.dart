import 'package:flow_echo/data/db/app_database.dart';
import 'package:flow_echo/data/repositories/recovery_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;
  late RecoveryRepository repository;
  final now = DateTime(2026, 11, 30, 20);

  setUp(() {
    database = AppDatabase(
      factory: databaseFactoryFfi,
      pathOverride: inMemoryDatabasePath,
    );
    repository = RecoveryRepository(database);
  });

  tearDown(() => database.close());

  test('恢复活动成功后统计次数增加', () async {
    final attemptId = await repository.startAttempt(
      activityId: 'stretch',
      startedAt: now,
      beforeScore: 30,
    );
    await repository.completeAttempt(
      attemptId: attemptId,
      completedAt: now.add(const Duration(minutes: 2)),
      afterScore: 60,
      succeeded: true,
    );

    final stats = await repository.statsByActivity();

    expect(stats['stretch']!.successCount, 1);
    expect(stats['stretch']!.failureCount, 0);
  });

  test('恢复活动失败次数会单独累计', () async {
    final attemptId = await repository.startAttempt(
      activityId: 'stretch',
      startedAt: now,
      beforeScore: 30,
    );
    await repository.completeAttempt(
      attemptId: attemptId,
      completedAt: now.add(const Duration(minutes: 2)),
      afterScore: 25,
      succeeded: false,
    );

    final stats = await repository.statsByActivity();

    expect(stats['stretch']!.successCount, 0);
    expect(stats['stretch']!.failureCount, 1);
  });
}

// 总结：测试恢复记录从开始到完成，确认成功和失败会分别累计。
