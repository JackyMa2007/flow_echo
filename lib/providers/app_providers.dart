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
import '../domain/engine/feature_extractor.dart';
import '../domain/engine/segmenter.dart';
import '../domain/engine/state_engine.dart';
import '../domain/fingerprint/fingerprint_gate.dart';
import '../domain/fingerprint/fingerprint_feature_builder.dart';
import '../domain/fingerprint/fingerprint_inference.dart';
import '../domain/fingerprint/fingerprint_statement.dart';
import '../domain/models/baseline_state.dart';
import '../domain/models/recovery_activity.dart';
import '../domain/recommendation/recovery_engine.dart';
import '../services/recovery_activity_loader.dart';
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
  return SensorSimulator(scenario: _demoScenario);
});
