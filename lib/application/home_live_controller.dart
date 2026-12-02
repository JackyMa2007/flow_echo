// ignore_for_file: prefer_initializing_formals

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../core/constants.dart';
import '../data/repositories/baseline_repository.dart';
import '../data/repositories/correction_repository.dart';
import '../data/repositories/state_repository.dart';
import '../data/repositories/task_repository.dart';
import '../domain/engine/evidence.dart';
import '../domain/engine/feature_extractor.dart';
import '../domain/engine/state_engine.dart';
import '../domain/engine/state_evaluation.dart';
import '../domain/models/baseline_state.dart';
import '../domain/models/correction.dart';
import '../domain/models/notification_decision.dart';
import '../domain/models/scene_session.dart';
import '../domain/models/sensor_window.dart';
import '../domain/models/state_snapshot.dart';
import '../domain/recommendation/copy_template.dart';
import '../domain/recommendation/task_matcher.dart';
import '../domain/scheduler/budget_manager.dart';
import '../domain/scheduler/notification_scheduler.dart';
import '../services/copy_service.dart';
import '../simulation/sensor_simulator.dart';
import 'scene_coordinator.dart';

/// 首页当前展示所需的完整数据。
class HomeLiveState {
  const HomeLiveState({
    required this.baseline,
    required this.session,
    required this.latestWindow,
    required this.evidence,
    required this.evaluation,
    required this.snapshot,
  });

  final BaselineState baseline;
  final SceneSession session;
  final SensorWindow latestWindow;
  final Evidence evidence;
  final StateEvaluation evaluation;

  /// 4.2.3：当前页面展示的持久化快照，纠错记录必须关联同一条快照 ID。
  final StateSnapshot snapshot;
}

/// 把模拟器、特征提取、状态引擎和场景切换串成首页实时数据流。
class HomeLiveController extends ChangeNotifier {
  HomeLiveController(
    this._simulator,
    this._baselineRepository,
    this._featureExtractor,
    this._stateEngine,
    this._sceneCoordinator, {
    StateRepository? stateRepository,
    CorrectionRepository? correctionRepository,
    TaskRepository? taskRepository,
    BudgetManager? budgetManager,
    NotificationScheduler? notificationScheduler,
    CopyService? copyService,
    TaskMatcher taskMatcher = const TaskMatcher(),
    this.tickInterval = SensorSimulator.sampleInterval,
    this.notificationRefreshInterval = const Duration(minutes: 1),
    this.initialSampleCount = minimumFeatureSamples,
  }) : _stateRepository = stateRepository,
       _correctionRepository = correctionRepository,
       _taskRepository = taskRepository,
       _budgetManager = budgetManager,
       _notificationScheduler = notificationScheduler,
       _copyService = copyService,
       _taskMatcher = taskMatcher;

  final SensorSimulator _simulator;
  final BaselineRepository _baselineRepository;
  final FeatureExtractor _featureExtractor;
  final StateEngine _stateEngine;
  final SceneCoordinator _sceneCoordinator;
  final StateRepository? _stateRepository;
  final CorrectionRepository? _correctionRepository;
  final TaskRepository? _taskRepository;
  final BudgetManager? _budgetManager;
  final NotificationScheduler? _notificationScheduler;
  final CopyService? _copyService;
  final TaskMatcher _taskMatcher;
  final Duration tickInterval;
  final Duration notificationRefreshInterval;
  final int initialSampleCount;
  final Uuid _uuid = const Uuid();

  final List<SensorWindow> _windows = [];
  HomeLiveState? _state;
  Timer? _timer;
  bool _initializing = false;
  bool _switching = false;
  bool _correctionBusy = false;
  String? _error;
  // 4.2.8～4.2.9：首页只保存一个主推荐及其推荐依据。
  TaskRecommendation? _recommendation;
  // 4.2.6：最近 7 天校准摘要。
  CalibrationSummary? _calibration;
  // 4.2.5：首页用于显示撤销入口的最近一次纠正。
  Correction? _latestCorrection;
  // 4.4：首页同时展示本地/云端文案、最近调度决策和剩余预算。
  StateCopy? _copy;
  NotificationDecision? _lastNotification;
  int _budgetRemaining = defaultDailyInterruptBudget;
  DateTime? _lastNotificationAt;
  Quadrant? _lastNaturalBreakQuadrant;
  bool _schedulingNotification = false;

  HomeLiveState? get state => _state;
  bool get isLoading => _initializing && _state == null;
  bool get isSwitching => _switching;
  bool get isCorrectionBusy => _correctionBusy;
  String? get error => _error;
  SceneType? get activeScene => _state?.session.scene;
  TaskRecommendation? get recommendation => _recommendation;
  CalibrationSummary? get calibration => _calibration;
  Correction? get latestCorrection => _latestCorrection;
  StateCopy? get copy => _copy;
  NotificationDecision? get lastNotification => _lastNotification;
  int get budgetRemaining => _budgetRemaining;

  Future<void> start() async {
    if (_state != null || _initializing) {
      return;
    }

    _initializing = true;
    _error = null;
    notifyListeners();

    try {
      final baseline = await _baselineRepository.getActive();
      var session = await _sceneCoordinator.restoreActiveSession();
      session ??= await _sceneCoordinator.startScene(SceneType.study);

      _simulator.setScene(session.scene);
      _seedWindows(session.startedAt);
      _emitState(baseline, session);
      await _refreshInsights();
      await _handleStateTransition(
        previous: Quadrant.fuzzy,
        current: _state!.evaluation.quadrant,
        forceDecision: true,
      );
      _timer ??= Timer.periodic(tickInterval, (_) => _tick());
    } catch (error) {
      _error = '模拟数据初始化失败：$error';
    } finally {
      _initializing = false;
      notifyListeners();
    }
  }

  Future<void> switchScene(SceneType scene) async {
    final current = _state;
    if (current == null || _switching || current.session.scene == scene) {
      return;
    }

    _switching = true;
    notifyListeners();

    try {
      final nextSession = await _sceneCoordinator.switchScene(scene);
      _simulator.setScene(scene);
      _windows.clear();
      _seedWindows(nextSession.startedAt);
      _emitState(current.baseline, nextSession);
      await _refreshInsights();
      await _handleStateTransition(
        previous: current.evaluation.quadrant,
        current: _state!.evaluation.quadrant,
        forceDecision: true,
      );
      _error = null;
    } catch (error) {
      _error = '场景切换失败：$error';
    } finally {
      _switching = false;
      notifyListeners();
    }
  }

  void _seedWindows(DateTime startedAt) {
    for (var index = 0; index < initialSampleCount; index++) {
      _windows.add(
        _simulator.next(
          now: startedAt.add(Duration(seconds: sampleWindowSeconds * index)),
        ),
      );
    }
  }

  void _tick() {
    final current = _state;
    if (current == null || _switching) {
      return;
    }

    _windows.add(_simulator.next());
    if (_windows.length > confidenceSampleTarget) {
      _windows.removeAt(0);
    }

    final previousQuadrant = current.evaluation.quadrant;
    _emitState(current.baseline, current.session);
    unawaited(_refreshInsights());
    final nextQuadrant = _state?.evaluation.quadrant;
    if (nextQuadrant != null) {
      unawaited(
        _handleStateTransition(
          previous: previousQuadrant,
          current: nextQuadrant,
        ),
      );
    }
  }

  void _emitState(
    BaselineState baseline,
    SceneSession session, {
    DateTime? calculatedAt,
  }) {
    final now = calculatedAt ?? DateTime.now();
    // 4.2.3：每次状态刷新都先计算证据和状态，再包装成可持久化快照。
    final evidence = _featureExtractor.extract(
      windows: _windows,
      baseline: baseline,
      scene: session.scene,
      now: now,
    );
    final evaluation = _stateEngine.evaluate(
      evidence: evidence,
      baseline: baseline,
    );
    final snapshot = _buildSnapshot(
      evaluation: evaluation,
      sceneSessionId: session.id,
      calculatedAt: now,
    );

    // 场景协调器保留最新状态，切换场景时可用于保存最终快照。
    _sceneCoordinator.updateEvaluation(evaluation);
    _state = HomeLiveState(
      baseline: baseline,
      session: session,
      latestWindow: _windows.last,
      evidence: evidence,
      evaluation: evaluation,
      snapshot: snapshot,
    );
    // 快照写入异步执行；用户立即纠错时，applyCorrection 还会再次确保落库。
    unawaited(_persistSnapshot(snapshot));
    notifyListeners();
  }

  /// 4.2.3～4.2.5：提交用户在纠错面板确认的修改。
  Future<Correction> applyCorrection(CorrectionDraft draft) async {
    final current = _state;
    final correctionRepository = _correctionRepository;
    final stateRepository = _stateRepository;
    if (current == null ||
        correctionRepository == null ||
        stateRepository == null) {
      throw StateError('纠错依赖尚未初始化');
    }
    if (_correctionBusy) {
      throw StateError('正在保存上一条纠正');
    }

    _correctionBusy = true;
    notifyListeners();
    try {
      // 先确保被纠正的原始快照已经存在。
      await stateRepository.insertSnapshot(current.snapshot);
      // 交给 Repository 原子完成纠正记录、临时基线、快照标记和片段降权。
      final correction = await correctionRepository.applyCorrection(draft);
      // 把刚生成的临时基线解析回内存，立即用于首页显示。
      final baseline = BaselineState.fromMap(correction.afterBaseline);
      SceneSession session = current.session;
      if (draft.correctedScene != null) {
        // 4.2.4：“场景标签错了”被确认后，同步更正会话与模拟器。
        session =
            await _sceneCoordinator.correctScene(draft.correctedScene!) ??
            current.session;
        _simulator.setScene(session.scene);
      }

      // 4.2.3：用户确认后立刻把地图坐标、象限和阈值改为纠正后的值。
      final evaluation = current.evaluation.copyWith(
        quadrant: draft.newQuadrant,
        investment: draft.newInvestment,
        depletion: draft.newDepletion,
        investmentThreshold: baseline.investmentThreshold,
        depletionThreshold: baseline.depletionThreshold,
        ambiguityReason: draft.newQuadrant == Quadrant.fuzzy
            ? AmbiguityReason.nearBoundary
            : null,
        clearAmbiguityReason: draft.newQuadrant != Quadrant.fuzzy,
      );
      final correctedSnapshot = _buildSnapshot(
        // 复用原快照 ID，保证 correction 表和首页显示的是同一条快照。
        id: current.snapshot.id,
        evaluation: evaluation,
        sceneSessionId: session.id,
        calculatedAt: DateTime.now(),
        corrected: true,
      );
      await stateRepository.insertSnapshot(correctedSnapshot);

      // 更新首页可观察状态，再刷新校准统计和任务推荐。
      _latestCorrection = correction;
      _state = HomeLiveState(
        baseline: baseline,
        session: session,
        latestWindow: current.latestWindow,
        evidence: current.evidence,
        evaluation: evaluation,
        snapshot: correctedSnapshot,
      );
      await _refreshInsights();
      notifyListeners();
      return correction;
    } finally {
      _correctionBusy = false;
      notifyListeners();
    }
  }

  /// 4.2.5：撤销最近一次纠正，恢复坐标、基线和场景标签。
  Future<void> undoCorrection(String correctionId) async {
    final current = _state;
    final correctionRepository = _correctionRepository;
    final stateRepository = _stateRepository;
    if (current == null ||
        correctionRepository == null ||
        stateRepository == null) {
      throw StateError('撤销依赖尚未初始化');
    }

    _correctionBusy = true;
    notifyListeners();
    try {
      // Repository 恢复旧基线和原片段权重，并写入 undone_at 保留审计记录。
      final correction = await correctionRepository.undoCorrection(
        correctionId,
      );
      final baseline = BaselineState.fromMap(correction.beforeBaseline);
      SceneSession session = current.session;
      if (correction.reason == CorrectionReason.wrongScene) {
        // 4.2.4：撤销场景错误时，从快照证据中找回纠正前场景。
        final originalSceneName = current.snapshot.evidence['scene'];
        if (originalSceneName is String) {
          final originalScene = SceneType.values.byName(originalSceneName);
          session =
              await _sceneCoordinator.correctScene(originalScene) ??
              current.session;
          _simulator.setScene(session.scene);
        }
      }

      // 恢复用户拖动前的坐标、象限和基线阈值。
      final evaluation = current.evaluation.copyWith(
        quadrant: correction.oldQuadrant,
        investment: correction.oldInvestment,
        depletion: correction.oldDepletion,
        investmentThreshold: baseline.investmentThreshold,
        depletionThreshold: baseline.depletionThreshold,
        ambiguityReason: correction.oldQuadrant == Quadrant.fuzzy
            ? AmbiguityReason.nearBoundary
            : null,
        clearAmbiguityReason: correction.oldQuadrant != Quadrant.fuzzy,
      );
      final restoredSnapshot = _buildSnapshot(
        // 撤销同样覆盖当前快照，避免留下两套互相矛盾的首页状态。
        id: current.snapshot.id,
        evaluation: evaluation,
        sceneSessionId: session.id,
        calculatedAt: DateTime.now(),
      );
      await stateRepository.insertSnapshot(restoredSnapshot);

      // 清除撤销入口，并重新加载统计与推荐。
      _latestCorrection = null;
      _state = HomeLiveState(
        baseline: baseline,
        session: session,
        latestWindow: current.latestWindow,
        evidence: current.evidence,
        evaluation: evaluation,
        snapshot: restoredSnapshot,
      );
      await _refreshInsights();
      notifyListeners();
    } finally {
      _correctionBusy = false;
      notifyListeners();
    }
  }

  /// 用户点击“不对”、拖动坐标或打开建议卡时记录 L3。
  /// L3 是正常交互，不消耗每日主动打扰预算。
  Future<void> recordUserInteraction() async {
    final scheduler = _notificationScheduler;
    final current = _state;
    if (scheduler == null || current == null) {
      return;
    }
    final decision = await scheduler.decide(
      state: current.evaluation,
      continuousDuration: Duration(
        minutes: current.evidence.continuousMinutes.round(),
      ),
      scene: current.session.scene,
      informationType: '用户主动查看状态',
      snapshotId: current.snapshot.id,
      userInitiated: true,
    );
    _lastNotification = decision;
    notifyListeners();
  }

  /// 关闭 L2 轻询问只影响页面展示，不删除用于周回顾的调度记录。
  void dismissNotification() {
    _lastNotification = null;
    notifyListeners();
  }

  /// 设置页修改预算或调度开关后，无需重启即可刷新首页文案和剩余次数。
  Future<void> refreshSettings() async {
    final budgetManager = _budgetManager;
    if (budgetManager == null) {
      return;
    }
    _budgetRemaining = await budgetManager.remainingToday();
    final current = _state;
    if (current != null) {
      _copy = _copyService?.buildLocal(
        state: current.evaluation,
        budgetRemaining: _budgetRemaining,
        task: _recommendation,
      );
    }
    notifyListeners();
  }

  Future<void> _persistSnapshot(StateSnapshot snapshot) async {
    try {
      // 轻量测试可以不注入数据库；正式应用由 Provider 注入。
      await _stateRepository?.insertSnapshot(snapshot);
    } catch (error) {
      _error = '状态快照保存失败：$error';
      notifyListeners();
    }
  }

  Future<void> _refreshInsights() async {
    final current = _state;
    if (current == null) {
      return;
    }
    final stateRepository = _stateRepository;
    final correctionRepository = _correctionRepository;
    final taskRepository = _taskRepository;

    try {
      TaskRecommendation? recommendation;
      if (taskRepository != null) {
        // 4.2.8～4.2.9：任务库只提供候选，Matcher 决定唯一主推荐和推荐依据。
        recommendation = _taskMatcher.recommend(
          state: current.evaluation,
          tasks: await taskRepository.enabledTasks(),
        );
      }
      CalibrationSummary? calibration;
      if (correctionRepository != null) {
        // 4.2.6：固定查询最近 7 天，页面不自行计算 SQL 或一致率。
        calibration = await correctionRepository.calibrationSummary(
          DateTime.now().subtract(const Duration(days: 7)),
        );
      }
      var budgetRemaining = _budgetRemaining;
      if (_budgetManager != null) {
        budgetRemaining = await _budgetManager.remainingToday();
      }
      // 异步查询期间如果状态已经切换，丢弃旧结果，避免旧推荐覆盖新场景。
      if (_state?.snapshot.id != current.snapshot.id) {
        return;
      }
      _recommendation = recommendation;
      _calibration = calibration;
      _budgetRemaining = budgetRemaining;
      _copy = _copyService?.buildLocal(
        state: current.evaluation,
        budgetRemaining: budgetRemaining,
        task: recommendation,
      );
      notifyListeners();

      // 先显示本地文本，再在后台尝试云端润色；云端失败不会影响页面。
      final local = _copy;
      final copyService = _copyService;
      if (local != null && copyService != null) {
        final polished = await copyService.polishOrLocal(
          local: local,
          state: current.evaluation,
        );
        if (_state?.snapshot.id == current.snapshot.id) {
          _copy = polished;
          notifyListeners();
        }
      }
    } catch (error) {
      if (stateRepository != null) {
        _error = '推荐数据刷新失败：$error';
        notifyListeners();
      }
    }
  }

  /// 4.4.4～4.4.5：象限跳变、场景切换和重新打开应用都属于自然间隙。
  /// 先投递价值最高的排队提醒，再按新状态决定是否产生下一条提醒。
  Future<void> _handleStateTransition({
    required Quadrant previous,
    required Quadrant current,
    bool forceDecision = false,
  }) async {
    final scheduler = _notificationScheduler;
    final homeState = _state;
    if (scheduler == null || homeState == null || _schedulingNotification) {
      return;
    }

    _schedulingNotification = true;
    try {
      final quadrantChanged = _lastNaturalBreakQuadrant != current;
      if (quadrantChanged || previous != current || forceDecision) {
        final delivered = await scheduler.onNaturalBreak(
          previous: previous,
          current: current,
        );
        if (delivered != null) {
          _lastNotification = delivered;
          _budgetRemaining = delivered.budgetRemaining;
          notifyListeners();
        }
      }
      _lastNaturalBreakQuadrant = current;

      final now = DateTime.now();
      final intervalElapsed =
          _lastNotificationAt == null ||
          now.difference(_lastNotificationAt!) >= notificationRefreshInterval;
      if (!forceDecision && !quadrantChanged && !intervalElapsed) {
        return;
      }

      final decision = await scheduler.decide(
        state: homeState.evaluation,
        continuousDuration: Duration(
          minutes: homeState.evidence.continuousMinutes.round(),
        ),
        scene: homeState.session.scene,
        informationType: _recommendation == null ? '状态恢复建议' : '下一步任务建议',
        snapshotId: homeState.snapshot.id,
        urgency: switch (current) {
          Quadrant.idle || Quadrant.struggle => 0.75,
          Quadrant.challenge => 0.65,
          Quadrant.flow || Quadrant.fuzzy => 0.40,
        },
        relevance: homeState.session.scene.participatesInTraining ? 0.90 : 0.45,
      );
      _lastNotificationAt = now;
      _lastNotification = decision;
      _budgetRemaining = decision.budgetRemaining;
      // 预算消耗后重建本地文案，让顺流卡上的剩余次数立即变化。
      _copy = _copyService?.buildLocal(
        state: homeState.evaluation,
        budgetRemaining: _budgetRemaining,
        task: _recommendation,
      );
      notifyListeners();
    } catch (error) {
      _error = '提醒调度失败：$error';
      notifyListeners();
    } finally {
      _schedulingNotification = false;
    }
  }

  StateSnapshot _buildSnapshot({
    String? id,
    required StateEvaluation evaluation,
    required String sceneSessionId,
    required DateTime calculatedAt,
    bool corrected = false,
  }) {
    // 快照同时保存模板文案和最终展示文案；当前阶段两者相同。
    final reason = evaluation.ambiguityText;
    final displayText = reason == null
        ? evaluation.quadrant.label
        : '${evaluation.quadrant.label}：$reason';
    return StateSnapshot(
      id: id ?? _uuid.v4(),
      sceneSessionId: sceneSessionId,
      calculatedAt: calculatedAt,
      investment: evaluation.investment,
      depletion: evaluation.depletion,
      confidence: evaluation.confidence,
      quadrant: evaluation.quadrant,
      ambiguityReason: evaluation.ambiguityReason,
      evidence: evaluation.evidence.toJson(),
      templateText: displayText,
      displayText: displayText,
      corrected: corrected,
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
