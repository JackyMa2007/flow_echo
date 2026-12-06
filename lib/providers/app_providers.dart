import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/home_live_controller.dart';
import '../application/scene_coordinator.dart';
import '../core/constants.dart';
import '../data/db/app_database.dart';
import '../data/repositories/baseline_repository.dart';
import '../data/repositories/correction_repository.dart';
import '../data/repositories/notification_repository.dart';
import '../data/repositories/recovery_repository.dart';
import '../data/repositories/scene_session_repository.dart';
import '../data/repositories/segment_repository.dart';
import '../data/repositories/state_repository.dart';
import '../data/repositories/task_repository.dart';
import '../data/repositories/weekly_review_repository.dart';
import '../domain/engine/feature_extractor.dart';
import '../domain/engine/segmenter.dart';
import '../domain/engine/state_engine.dart';
import '../domain/fingerprint/fingerprint_gate.dart';
import '../domain/fingerprint/fingerprint_feature_builder.dart';
import '../domain/fingerprint/fingerprint_inference.dart';
import '../domain/fingerprint/fingerprint_statement.dart';
import '../domain/models/baseline_state.dart';
import '../domain/models/recovery_activity.dart';
import '../domain/models/notification_decision.dart';
import '../domain/models/weekly_review.dart';
import '../domain/recommendation/cloud_polisher.dart';
import '../domain/recommendation/recovery_engine.dart';
import '../domain/scheduler/budget_manager.dart';
import '../domain/scheduler/notification_scheduler.dart';
import '../services/copy_service.dart';
import '../services/csv_export_service.dart';
import '../services/demo_data_seeder.dart';
import '../services/recovery_activity_loader.dart';
import '../simulation/demo_sensor_simulator.dart';
import '../simulation/sensor_simulator.dart';
import '../simulation/simulation_scenario.dart';

const String _demoScenarioName = String.fromEnvironment(
  'DEMO_SCENARIO',
  defaultValue: 'flow',
);

final SimulationScenario _demoScenario = SimulationScenario.values.firstWhere(
  (scenario) => scenario.name == _demoScenarioName,
  orElse: () => SimulationScenario.flow,
);

class SimulationScenarioController extends Notifier<SimulationScenario> {
  @override
  SimulationScenario build() => _demoScenario;

  void select(SimulationScenario scenario) {
    state = scenario;
  }
}

final simulationScenarioProvider =
    NotifierProvider<SimulationScenarioController, SimulationScenario>(
      SimulationScenarioController.new,
    );

final databaseProvider = Provider<AppDatabase>((ref) {
  throw StateError('databaseProvider must be overridden during startup.');
});

final stateRepositoryProvider = Provider<StateRepository>((ref) {
  return StateRepository(ref.watch(databaseProvider));
});

final segmentRepositoryProvider = Provider<SegmentRepository>((ref) {
  return SegmentRepository(ref.watch(databaseProvider));
});

final taskRepositoryProvider = Provider<TaskRepository>((ref) {
  return TaskRepository(ref.watch(databaseProvider));
});

final notificationRepositoryProvider = Provider<NotificationRepository>((ref) {
  return NotificationRepository(ref.watch(databaseProvider));
});

final budgetManagerProvider = Provider<BudgetManager>((ref) {
  return BudgetManager(ref.watch(databaseProvider));
});

final interruptSettingsProvider = FutureProvider<InterruptSettingsSnapshot>((
  ref,
) {
  return ref.watch(budgetManagerProvider).loadSettings();
});

/// 4.4：调度器与首页共用同一个预算和日志仓库。
final notificationSchedulerProvider = Provider<NotificationScheduler>((ref) {
  return NotificationScheduler(
    budgetManager: ref.watch(budgetManagerProvider),
    repository: ref.watch(notificationRepositoryProvider),
  );
});

final cloudPolisherProvider = Provider<CloudPolisher>((ref) {
  final polisher = CloudPolisher();
  ref.onDispose(polisher.dispose);
  return polisher;
});

final copyServiceProvider = Provider<CopyService>((ref) {
  return CopyService(polisher: ref.watch(cloudPolisherProvider));
});

/// 第五周：CSV 服务在用户点击导出后才读取数据库。
final csvExportServiceProvider = Provider<CsvExportService>((ref) {
  return CsvExportService(ref.watch(databaseProvider));
});

final demoDataSeederProvider = Provider<DemoDataSeeder>((ref) {
  return DemoDataSeeder(ref.watch(databaseProvider));
});

final correctionRepositoryProvider = Provider<CorrectionRepository>((ref) {
  return CorrectionRepository(ref.watch(databaseProvider));
});

final sceneSessionRepositoryProvider = Provider<SceneSessionRepository>((ref) {
  return SceneSessionRepository(ref.watch(databaseProvider));
});

/// 全局只创建一个协调器，保证当前场景不会因页面刷新而丢失。
final sceneCoordinatorProvider = Provider<SceneCoordinator>((ref) {
  return SceneCoordinator(
    ref.watch(sceneSessionRepositoryProvider),
    stateRepository: ref.watch(stateRepositoryProvider),
    segmenter: ref.watch(segmenterProvider),
  );
});

final segmenterProvider = Provider<Segmenter>((ref) {
  return const Segmenter();
});

final fingerprintGateProvider = Provider<FingerprintGate>((ref) {
  return const FingerprintGate();
});

/// 页面读取这个Provider时，会从本地片段表计算是否达到指纹门槛。
final fingerprintStatusProvider = FutureProvider<FingerprintGateResult>((
  ref,
) async {
  final stats = await ref.watch(segmentRepositoryProvider).trainingStats();
  return ref
      .watch(fingerprintGateProvider)
      .check(
        sampleCount: stats.validTrainingCount,
        coveredDays: stats.coveredDays,
      );
});

final fingerprintFeatureBuilderProvider = Provider<FingerprintFeatureBuilder>((
  ref,
) {
  return const FingerprintFeatureBuilder();
});

final fingerprintStatementProvider = Provider<FingerprintStatement>((ref) {
  return const FingerprintStatement();
});

final fingerprintInferenceProvider = FutureProvider<FingerprintInference>((
  ref,
) async {
  final inference = FingerprintInference();
  await inference.load();
  ref.onDispose(inference.dispose);
  return inference;
});

/// 只有达到样本门槛后才加载TFLite，避免无意义地初始化模型。
final fingerprintReportProvider = FutureProvider<FingerprintReport>((
  ref,
) async {
  final gate = await ref.watch(fingerprintStatusProvider.future);
  if (!gate.canInfer) {
    return FingerprintReport(gate: gate);
  }

  final segments = await ref
      .watch(segmentRepositoryProvider)
      .trainingSegments();
  final features = ref.watch(fingerprintFeatureBuilderProvider).build(segments);
  final inference = await ref.watch(fingerprintInferenceProvider.future);
  final probability = await inference.predict(features);
  final counterExamples = segments
      .where((segment) => segment.label != 'flow')
      .length;
  final statement = ref
      .watch(fingerprintStatementProvider)
      .build(
        probability: probability,
        sampleCount: segments.length,
        counterExampleCount: counterExamples,
      );
  return FingerprintReport(
    gate: gate,
    probability: probability,
    statement: statement,
    counterExampleCount: counterExamples,
  );
});

final recoveryRepositoryProvider = Provider<RecoveryRepository>((ref) {
  return RecoveryRepository(ref.watch(databaseProvider));
});

final recoveryActivityLoaderProvider = Provider<RecoveryActivityLoader>((ref) {
  return const RecoveryActivityLoader();
});

final recoveryActivitiesProvider = FutureProvider<List<RecoveryActivity>>((
  ref,
) {
  return ref.watch(recoveryActivityLoaderProvider).load();
});

final recoveryEngineProvider = Provider<RecoveryEngine>((ref) {
  return const RecoveryEngine();
});

final weeklyReviewRepositoryProvider = Provider<WeeklyReviewRepository>((ref) {
  return WeeklyReviewRepository(ref.watch(databaseProvider));
});

/// 4.4.9～4.4.10：页面每次读取都会按当前时间重新聚合最近 7 天。
final weeklyReviewProvider = FutureProvider<WeeklyReviewData>((ref) async {
  final activities = await ref.watch(recoveryActivitiesProvider.future);
  return ref
      .watch(weeklyReviewRepositoryProvider)
      .buildWeeklyReview(
        DateTime.now(),
        recoveryActivityNames: {
          for (final activity in activities) activity.id: activity.name,
        },
      );
});

/// 测试构建中的通知日志页使用最近 7 天记录。
final notificationLogProvider = FutureProvider<List<NotificationDecision>>((
  ref,
) {
  final now = DateTime.now();
  return ref
      .watch(notificationRepositoryProvider)
      .decisionsBetween(now.subtract(const Duration(days: 7)), now);
});

/// 当前场景的微恢复活动推荐，相同场景会缓存加载结果。
final recoveryRecommendationProvider =
    FutureProvider.family<RecoveryRecommendation?, SceneType>((
      ref,
      scene,
    ) async {
      final activities = await ref.watch(recoveryActivitiesProvider.future);
      final stats = await ref
          .watch(recoveryRepositoryProvider)
          .statsByActivity();
      return ref
          .watch(recoveryEngineProvider)
          .recommend(scene: scene, activities: activities, stats: stats);
    });

/// 首页实时数据控制器。页面销毁时同步取消定时器和监听器。
final homeLiveControllerProvider = Provider<HomeLiveController>((ref) {
  final controller = HomeLiveController(
    ref.watch(sensorSimulatorProvider),
    ref.watch(baselineRepositoryProvider),
    ref.watch(featureExtractorProvider),
    ref.watch(stateEngineProvider),
    ref.watch(sceneCoordinatorProvider),
    stateRepository: ref.watch(stateRepositoryProvider),
    correctionRepository: ref.watch(correctionRepositoryProvider),
    taskRepository: ref.watch(taskRepositoryProvider),
    budgetManager: ref.watch(budgetManagerProvider),
    notificationScheduler: ref.watch(notificationSchedulerProvider),
    copyService: ref.watch(copyServiceProvider),
    initialSampleCount: confidenceSampleTarget,
  );
  ref.onDispose(controller.dispose);
  return controller;
});

final baselineRepositoryProvider = Provider<BaselineRepository>((ref) {
  return BaselineRepository(ref.watch(databaseProvider));
});

// 页面读取这个 Provider 时，会自动拿到当前基线；首次使用会创建默认基线。
final activeBaselineProvider = FutureProvider<BaselineState>((ref) {
  return ref.watch(baselineRepositoryProvider).getActive();
});

// 特征提取器不保存用户状态，可以安全复用同一个实例。
final featureExtractorProvider = Provider<FeatureExtractor>((ref) {
  return const FeatureExtractor();
});

// 状态判定引擎不保存数据，可以复用同一个无状态实例。
final stateEngineProvider = Provider<StateEngine>((ref) {
  return const StateEngine();
});

final sensorSimulatorProvider = Provider<SensorSimulator>((ref) {
  return DemoSensorSimulator(scenario: ref.watch(simulationScenarioProvider));
});
