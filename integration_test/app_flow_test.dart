import 'dart:io';

import 'package:flow_echo/app.dart';
import 'package:flow_echo/data/db/app_database.dart';
import 'package:flow_echo/data/repositories/segment_repository.dart';
import 'package:flow_echo/data/repositories/weekly_review_repository.dart';
import 'package:flow_echo/domain/fingerprint/fingerprint_gate.dart';
import 'package:flow_echo/providers/app_providers.dart';
import 'package:flow_echo/services/demo_data_seeder.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('28 天种子解锁指纹并加载完整周回顾', (tester) async {
    final isDesktop =
        Platform.isWindows || Platform.isLinux || Platform.isMacOS;
    if (isDesktop) {
      sqfliteFfiInit();
    }
    final database = AppDatabase(
      factory: isDesktop ? databaseFactoryFfi : databaseFactory,
      pathOverride: isDesktop ? inMemoryDatabasePath : null,
    );
    addTearDown(database.close);

    final now = DateTime.now();
    final summary = await DemoDataSeeder(
      database,
      clock: () => now,
    ).seed28Days();
    final stats = await SegmentRepository(database).trainingStats();
    final gate = const FingerprintGate().check(
      sampleCount: stats.validTrainingCount,
      coveredDays: stats.coveredDays,
    );
    final review = await WeeklyReviewRepository(database)
        .buildWeeklyReview(now);

    expect(summary.segmentCount, 28);
    expect(gate.canInfer, isTrue);
    expect(review.dataDayCount, 7);

    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(database)],
    );
    addTearDown(container.dispose);
    final fingerprintStatus = await container.read(
      fingerprintStatusProvider.future,
    );
    final weeklyData = await container.read(weeklyReviewProvider.future);
    expect(fingerprintStatus.canInfer, isTrue);
    expect(weeklyData.hasFullCoverage, isTrue);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const FlowEchoApp(),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('心流回响'), findsWidgets);
    expect(find.text('首页'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}

// 总结：集成测试先导入 28 天种子，再验证指纹门槛和周回顾覆盖，
// 最后启动完整应用并确认首页可以正常显示。
