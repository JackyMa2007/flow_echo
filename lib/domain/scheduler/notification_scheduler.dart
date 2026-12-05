// ignore_for_file: prefer_initializing_formals

import 'package:uuid/uuid.dart';

import '../../core/constants.dart';
import '../../data/repositories/notification_repository.dart';
import '../engine/state_evaluation.dart';
import '../models/notification_decision.dart';
import 'budget_manager.dart';
import 'interrupt_cost.dart';

/// 4.4.1～4.4.5：把打扰代价、预算、L0～L3 和延迟投递串成一个决策器。
///
/// `decide` 只生成并保存决策，不直接调用系统通知 API。页面或后续通知服务
/// 可以读取返回结果决定展示轻询问；正式产品也不必把内部阈值暴露给用户。
class NotificationScheduler {
  NotificationScheduler({
    required BudgetManager budgetManager,
    required NotificationRepository repository,
    InterruptCostEngine costEngine = const InterruptCostEngine(),
    Duration historicalRecoveryMedian = const Duration(minutes: 3),
    DateTime Function()? clock,
  }) : _budgetManager = budgetManager,
       _repository = repository,
       _costEngine = costEngine,
       _historicalRecoveryMedian = historicalRecoveryMedian,
       _clock = clock ?? DateTime.now;

  final BudgetManager _budgetManager;
  final NotificationRepository _repository;
  final InterruptCostEngine _costEngine;
  final Duration _historicalRecoveryMedian;
  final DateTime Function() _clock;
  final Uuid _uuid = const Uuid();

  Future<NotificationDecision> decide({
    required StateEvaluation state,
    required Duration continuousDuration,
    required SceneType scene,
    required String informationType,
    String? snapshotId,
    bool userInitiated = false,
    double urgency = 0.55,
    double relevance = 0.80,
    double userPermission = 1.0,
  }) async {
    final now = _clock();
    final remainingBefore = await _budgetManager.remainingToday(now: now);
    final schedulerEnabled = await _budgetManager.schedulerEnabled();

    // L3 表示用户主动打开卡片或拖动坐标，是正常交互，不消耗主动打扰预算。
    if (userInitiated) {
      return _save(
        snapshotId: snapshotId,
        level: NotificationLevel.l3,
        cost: 0,
        value: 1,
        budgetRemaining: remainingBefore,
        queued: false,
        reason: '用户主动进行状态交互',
        stateCode: state.quadrant.name,
        deliveredAt: now,
      );
    }

    if (!schedulerEnabled) {
      return _save(
        snapshotId: snapshotId,
        level: NotificationLevel.l0,
        cost: 0,
        value: 0,
        budgetRemaining: remainingBefore,
        queued: false,
        reason: '调度开关已关闭，保持静默',
        stateCode: state.quadrant.name,
      );
    }

    final evaluation = _costEngine.evaluate(
      state: state,
      continuousDuration: continuousDuration,
      historicalRecoveryMedian: _historicalRecoveryMedian,
      scene: scene,
      urgency: urgency,
      relevance: relevance,
      userPermission: userPermission,
    );

    // 顺流默认静默；只有超过 90 分钟或久坐超阈值且信息价值可接受时，
    // 才产生一次极轻触觉模拟事件，不占用每日 L2 预算。
    if (state.quadrant == Quadrant.flow) {
      final longFlow = continuousDuration.inMinutes >= flowLightTouchMinutes;
      final longSedentary =
          state.evidence.sedentaryMinutes >= idleSedentaryMinutes;
      if ((longFlow || longSedentary) && evaluation.shouldInterrupt) {
        return _save(
          snapshotId: snapshotId,
          level: NotificationLevel.l1,
          cost: evaluation.cost,
          value: evaluation.value,
          budgetRemaining: remainingBefore,
          queued: false,
          reason: '${longFlow ? '顺流超过 90 分钟' : '久坐超过阈值'}，触发极轻触觉',
          stateCode: state.quadrant.name,
          deliveredAt: now,
        );
      }
      return _save(
        snapshotId: snapshotId,
        level: NotificationLevel.l0,
        cost: evaluation.cost,
        value: evaluation.value,
        budgetRemaining: remainingBefore,
        queued: false,
        reason: '顺流阶段价值未高于打扰代价，保持静默',
        stateCode: state.quadrant.name,
      );
    }

    final canAsk =
        state.quadrant == Quadrant.challenge ||
        state.quadrant == Quadrant.idle ||
        state.quadrant == Quadrant.struggle;
    if (!canAsk || !evaluation.shouldInterrupt) {
      return _save(
        snapshotId: snapshotId,
        level: NotificationLevel.l0,
        cost: evaluation.cost,
        value: evaluation.value,
        budgetRemaining: remainingBefore,
        queued: false,
        reason: canAsk ? evaluation.reason : '模糊状态继续观察，保持静默',
        stateCode: state.quadrant.name,
      );
    }

    final consumed = await _budgetManager.consumeActiveInterrupt(now: now);
    final remainingAfter = await _budgetManager.remainingToday(now: now);
    return _save(
      snapshotId: snapshotId,
      level: NotificationLevel.l2,
      cost: evaluation.cost,
      value: evaluation.value,
      budgetRemaining: remainingAfter,
      queued: !consumed,
      reason: consumed
          ? '$informationType：${evaluation.reason}'
          : '$informationType：今日预算已用完，进入延迟队列',
      stateCode: state.quadrant.name,
      deliveredAt: consumed ? now : null,
    );
  }

  /// 在象限跳变、学习片段完成、场景切换或重新打开应用时调用。
  ///
  /// 多条排队提醒只投递价值最高的一条；其余记录转为“已合并”素材，
  /// 保留在数据库中供周回顾统计，但不再打扰用户。
  Future<NotificationDecision?> onNaturalBreak({
    required Quadrant previous,
    required Quadrant current,
  }) async {
    final queued = await _repository.queuedDecisions();
    if (queued.isEmpty) {
      return null;
    }
    queued.sort((a, b) {
      final valueOrder = b.value.compareTo(a.value);
      return valueOrder == 0 ? a.createdAt.compareTo(b.createdAt) : valueOrder;
    });
    final best = queued.first;
    final now = _clock();
    final consumed = await _budgetManager.consumeActiveInterrupt(now: now);
    final remaining = await _budgetManager.remainingToday(now: now);
    if (!consumed) {
      return best;
    }

    await _repository.markDelivered(best.id, deliveredAt: now);
    for (final other in queued.skip(1)) {
      await _repository.markMerged(other.id, note: '已合并到价值更高的一条提醒或周回顾素材');
    }
    return NotificationDecision(
      id: best.id,
      createdAt: best.createdAt,
      snapshotId: best.snapshotId,
      level: best.level,
      cost: best.cost,
      value: best.value,
      budgetRemaining: remaining,
      queued: false,
      reason: '${best.reason}；在${previous.label}切换到${current.label}的自然间隙投递',
      stateCode: current.name,
      deliveredAt: now,
    );
  }

  Future<NotificationDecision> _save({
    required String? snapshotId,
    required NotificationLevel level,
    required double cost,
    required double value,
    required int budgetRemaining,
    required bool queued,
    required String reason,
    required String? stateCode,
    DateTime? deliveredAt,
  }) async {
    final decision = NotificationDecision(
      id: _uuid.v4(),
      createdAt: _clock(),
      snapshotId: snapshotId ?? '',
      level: level,
      cost: cost,
      value: value,
      budgetRemaining: budgetRemaining,
      queued: queued,
      reason: reason,
      stateCode: stateCode,
      deliveredAt: deliveredAt,
    );
    await _repository.saveDecision(decision);
    return decision;
  }
}

/// 总结：这个文件负责选择 L0/L1/L2/L3、原子消耗每日 L2 预算，
/// 并在自然间隙合并并投递排队提醒；真正的系统通知由页面层另行决定。
