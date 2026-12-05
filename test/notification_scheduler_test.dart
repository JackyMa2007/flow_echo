import 'package:flow_echo/core/constants.dart';
import 'package:flow_echo/data/db/app_database.dart';
import 'package:flow_echo/data/repositories/notification_repository.dart';
import 'package:flow_echo/domain/engine/evidence.dart';
import 'package:flow_echo/domain/engine/state_evaluation.dart';
import 'package:flow_echo/domain/scheduler/budget_manager.dart';
import 'package:flow_echo/domain/scheduler/notification_scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;
  late BudgetManager budgetManager;
  late NotificationScheduler scheduler;
  final fixedNow = DateTime(2026, 12, 2, 10);

  setUp(() {
    database = AppDatabase(
      factory: databaseFactoryFfi,
      pathOverride: inMemoryDatabasePath,
    );
    budgetManager = BudgetManager(database);
    scheduler = NotificationScheduler(
      budgetManager: budgetManager,
      repository: NotificationRepository(database),
      clock: () => fixedNow,
    );
  });

  tearDown(() => database.close());

  test('顺流且代价高时返回 L0 静默', () async {
    final decision = await scheduler.decide(
      state: _evaluation(
        quadrant: Quadrant.flow,
        investment: 0.80,
        depletion: 0.30,
        continuousMinutes: 95,
      ),
      continuousDuration: const Duration(minutes: 95),
      scene: SceneType.study,
      informationType: '恢复建议',
      urgency: 0.40,
    );

    expect(decision.level, NotificationLevel.l0);
    expect(decision.deliveredAt, isNull);
    expect(decision.budgetRemaining, defaultDailyInterruptBudget);
  });

  test('顺流超过 90 分钟且代价可接受时返回 L1，不消耗预算', () async {
    final decision = await scheduler.decide(
      state: _evaluation(
        quadrant: Quadrant.flow,
        investment: 0.80,
        depletion: 0.30,
        continuousMinutes: 95,
      ),
      continuousDuration: const Duration(minutes: 95),
      scene: SceneType.rest,
      informationType: '轻触觉',
      urgency: 0.40,
    );

    expect(decision.level, NotificationLevel.l1);
    expect(decision.deliveredAt, isNotNull);
    expect(await budgetManager.usedToday(now: fixedNow), 0);
  });

  test('L2 消耗预算，第四次进入延迟队列并在间隙投递最高价值项', () async {
    for (var index = 0; index < 3; index++) {
      final decision = await scheduler.decide(
        state: _evaluation(
          quadrant: Quadrant.idle,
          investment: 0.30,
          depletion: 0.40,
          continuousMinutes: 45,
        ),
        continuousDuration: const Duration(minutes: 45),
        scene: SceneType.study,
        informationType: '空转提醒',
        urgency: 0.75,
      );
      expect(decision.level, NotificationLevel.l2);
      expect(decision.queued, isFalse);
    }

    final queued = await scheduler.decide(
      state: _evaluation(
        quadrant: Quadrant.idle,
        investment: 0.30,
        depletion: 0.40,
        continuousMinutes: 45,
      ),
      continuousDuration: const Duration(minutes: 45),
      scene: SceneType.study,
      informationType: '空转提醒',
      urgency: 0.90,
    );
    expect(queued.level, NotificationLevel.l2);
    expect(queued.queued, isTrue);
    expect(queued.deliveredAt, isNull);

    await budgetManager.setDailyBudget(4);
    final delivered = await scheduler.onNaturalBreak(
      previous: Quadrant.idle,
      current: Quadrant.challenge,
    );
    expect(delivered, isNotNull);
    expect(delivered!.deliveredAt, isNotNull);
    expect(delivered.queued, isFalse);
    expect(await budgetManager.usedToday(now: fixedNow), 4);
  });

  test('L3 和调度关闭都不消耗 L2 预算', () async {
    final interaction = await scheduler.decide(
      state: _evaluation(
        quadrant: Quadrant.challenge,
        investment: 0.70,
        depletion: 0.75,
        continuousMinutes: 60,
      ),
      continuousDuration: const Duration(minutes: 60),
      scene: SceneType.study,
      informationType: '主动查看',
      userInitiated: true,
    );
    expect(interaction.level, NotificationLevel.l3);
    expect(await budgetManager.usedToday(now: fixedNow), 0);

    await budgetManager.setSchedulerEnabled(false);
    final disabled = await scheduler.decide(
      state: _evaluation(
        quadrant: Quadrant.idle,
        investment: 0.30,
        depletion: 0.40,
        continuousMinutes: 45,
      ),
      continuousDuration: const Duration(minutes: 45),
      scene: SceneType.study,
      informationType: '空转提醒',
    );
    expect(disabled.level, NotificationLevel.l0);
    expect(await budgetManager.usedToday(now: fixedNow), 0);
  });
}

StateEvaluation _evaluation({
  required Quadrant quadrant,
  required double investment,
  required double depletion,
  required double continuousMinutes,
}) {
  return StateEvaluation(
    quadrant: quadrant,
    investment: investment,
    depletion: depletion,
    confidence: 0.82,
    investmentThreshold: 0.55,
    depletionThreshold: 0.55,
    evidence: Evidence(
      heartRate: 82,
      baselineHeartRate: 72,
      heartRateZ: 1.6,
      hrv: 42,
      baselineHrv: 52,
      hrvDrop: 0.19,
      sedentaryMinutes: 45,
      sedentaryScore: 0.7,
      inputActivity: 0.18,
      inputScore: 0.18,
      unlockScore: 0.2,
      switchPenalty: 0.1,
      continuityScore: 1,
      continuousMinutes: continuousMinutes,
      sceneRelevance: 1,
      investment: investment,
      depletion: depletion,
      confidence: 0.82,
      sampleCount: 12,
      hasCompleteData: true,
      hasLargeGap: false,
      idleTripleSatisfied: quadrant == Quadrant.idle,
    ),
  );
}

// 总结：这组测试覆盖顺流 L0、L1 不耗预算、L2 预算耗尽入队、
// 自然间隙投递、L3 和调度关闭，共 4 个测试场景。
