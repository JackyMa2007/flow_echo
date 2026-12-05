import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../application/home_live_controller.dart';
import '../../core/constants.dart';
import '../../domain/models/correction.dart';
import '../../domain/models/notification_decision.dart';
import '../../domain/models/recovery_activity.dart';
import '../../domain/recommendation/copy_template.dart';
import '../../domain/recommendation/task_matcher.dart';
import '../../providers/app_providers.dart';
import '../correction/correction_sheet.dart';
import 'widgets/flow_map.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(ref.read(homeLiveControllerProvider).start());
      }
    });
  }

  Future<bool> _openCorrection(
    HomeLiveState state,
    double newInvestment,
    double newDepletion,
  ) async {
    // 打开纠错面板属于用户主动交互，按 L3 记录且不消耗主动打扰预算。
    unawaited(ref.read(homeLiveControllerProvider).recordUserInteraction());
    // 4.2.3：拖动松手后先打开原因面板，不直接修改数据库。
    final result = await showModalBottomSheet<CorrectionSheetResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: false,
      builder: (context) => CorrectionSheet(
        oldInvestment: state.evaluation.investment,
        oldDepletion: state.evaluation.depletion,
        newInvestment: newInvestment,
        newDepletion: newDepletion,
        currentScene: state.session.scene,
      ),
    );
    // 用户取消时返回 false，FlowMap 会清除预览并恢复原坐标。
    if (result == null || !mounted) {
      return false;
    }

    try {
      // 4.2.4～4.2.5：把坐标、原因、证据和快照 ID 组成纠错草稿。
      await ref
          .read(homeLiveControllerProvider)
          .applyCorrection(
            CorrectionDraft(
              snapshotId: state.snapshot.id,
              reason: result.reason,
              oldInvestment: state.evaluation.investment,
              oldDepletion: state.evaluation.depletion,
              newInvestment: newInvestment,
              newDepletion: newDepletion,
              oldQuadrant: state.evaluation.quadrant,
              newQuadrant: _quadrantAt(
                // 拖动只给新坐标，这里按当前阈值重新推导目标象限。
                newInvestment,
                newDepletion,
                state.evaluation.investmentThreshold,
                state.evaluation.depletionThreshold,
              ),
              evidence: state.evidence.toJson(),
              // 只有“场景标签错了”时该字段才非空。
              correctedScene: result.correctedScene,
            ),
          );
      if (mounted) {
        // 事务成功后才提示用户，避免界面声称保存成功但数据库实际失败。
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已记录纠正，并更新临时基线')));
      }
      return true;
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('纠正保存失败：$error')));
      }
      return false;
    }
  }

  Future<void> _undo(HomeLiveController controller, String id) async {
    try {
      // 4.2.5：撤销操作由 Controller 统一恢复基线和页面状态。
      await controller.undoCorrection(id);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已撤销纠正')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('撤销失败：$error')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // 切换演示剧本会重建控制器；新实例必须再次启动，否则会停在加载态。
    ref.listen<HomeLiveController>(homeLiveControllerProvider, (
      previous,
      next,
    ) {
      if (previous != next) {
        unawaited(next.start());
      }
    });
    final controller = ref.watch(homeLiveControllerProvider);

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final state = controller.state;
        if (state == null) {
          return _LoadingOrError(controller: controller);
        }
        final recoveryAsync = ref.watch(
          recoveryRecommendationProvider(state.session.scene),
        );

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            // 场景区：切换场景会结束旧会话并开始新会话。
            Text('当前场景', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SegmentedButton<SceneType>(
                showSelectedIcon: false,
                segments: SceneType.values
                    .map(
                      (scene) => ButtonSegment<SceneType>(
                        value: scene,
                        label: Text(scene.label),
                      ),
                    )
                    .toList(growable: false),
                selected: {state.session.scene},
                onSelectionChanged: controller.isSwitching
                    ? null
                    : (selection) {
                        unawaited(controller.switchScene(selection.first));
                      },
              ),
            ),
            const SizedBox(height: 20),
            Text('心流地图', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 10),
            FlowMap(
              // 4.2.2～4.2.3：地图拖动结束后，回调首页打开纠错面板。
              investment: state.evaluation.investment,
              depletion: state.evaluation.depletion,
              confidence: state.evaluation.confidence,
              quadrant: state.evaluation.quadrant,
              onCorrectionRequested: controller.isCorrectionBusy
                  ? null
                  : (investment, depletion) =>
                        _openCorrection(state, investment, depletion),
            ),
            const SizedBox(height: 20),
            _StateOverview(
              // 状态卡中的“不对”和地图拖动进入同一套纠错流程。
              state: state,
              copy: controller.copy,
              onWrong: controller.isCorrectionBusy
                  ? null
                  : () => _openCorrection(
                      state,
                      state.evaluation.investment,
                      state.evaluation.depletion,
                    ),
            ),
            const SizedBox(height: 20),
            _Coordinates(state: state),
            const SizedBox(height: 20),
            _EvidenceSummary(state: state),
            const SizedBox(height: 20),
            _CalibrationCard(
              // 4.2.6：最新纠正、撤销按钮和 7 天统计。
              summary: controller.calibration,
              latestCorrection: controller.latestCorrection,
              busy: controller.isCorrectionBusy,
              onUndo: controller.latestCorrection == null
                  ? null
                  : () => _undo(controller, controller.latestCorrection!.id),
            ),
            const SizedBox(height: 20),
            _SchedulerCard(
              // 4.4.3～4.4.5：只展示用户可见的轻询问、队列和预算，
              // L0 的内部原因只在测试构建的通知日志页查看。
              decision: controller.lastNotification,
              message: controller.copy?.body,
              budgetRemaining: controller.budgetRemaining,
              onDismiss: controller.dismissNotification,
            ),
            const SizedBox(height: 20),
            _RecommendationCard(
              // 4.2.8～4.2.9：首页只显示 Controller 选出的唯一任务。
              state: state,
              recommendation: controller.recommendation,
              recovery: recoveryAsync.value,
              onOpenTasks: () => context.push('/tasks'),
            ),
          ],
        );
      },
    );
  }
}

class _LoadingOrError extends StatelessWidget {
  const _LoadingOrError({required this.controller});

  final HomeLiveController controller;

  @override
  Widget build(BuildContext context) {
    if (controller.error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_outlined, size: 42),
              const SizedBox(height: 12),
              Text(controller.error!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => controller.start(),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }

    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(),
          SizedBox(height: 14),
          Text('正在准备模拟数据'),
        ],
      ),
    );
  }
}

class _StateOverview extends StatelessWidget {
  // 4.2.3：展示当前状态，并允许用户通过“不对”进入纠错。
  const _StateOverview({
    required this.state,
    required this.copy,
    required this.onWrong,
  });

  final HomeLiveState state;
  final StateCopy? copy;
  final VoidCallback? onWrong;

  @override
  Widget build(BuildContext context) {
    final evaluation = state.evaluation;
    final color = _quadrantColor(evaluation.quadrant);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  evaluation.quadrant.label,
                  style: Theme.of(context).textTheme.headlineSmall
                      ?.copyWith(color: color, fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                '置信度 ${(evaluation.confidence * 100).round()}%',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            copy?.body ?? _quadrantDescription(evaluation.quadrant),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          if (copy != null) ...[
            const SizedBox(height: 6),
            Text(
              copy!.source == CopySource.cloud ? '文案已通过一致性校验' : '本地模板文案',
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              TextButton.icon(
                // 与拖动地图不同，这里不改变坐标，只允许修正原因或场景。
                onPressed: onWrong,
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('不对'),
              ),
              if (state.snapshot.corrected)
                Chip(
                  visualDensity: VisualDensity.compact,
                  avatar: const Icon(Icons.check_circle_outline, size: 16),
                  label: const Text('已纠正'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SchedulerCard extends StatelessWidget {
  const _SchedulerCard({
    required this.decision,
    required this.message,
    required this.budgetRemaining,
    required this.onDismiss,
  });

  final NotificationDecision? decision;
  final String? message;
  final int budgetRemaining;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final item = decision;
    final showPrompt = item?.level == NotificationLevel.l2 && !item!.queued;
    final showQueued = item?.level == NotificationLevel.l2 && item!.queued;
    final showHaptic = item?.level == NotificationLevel.l1;
    final showInteraction = item?.level == NotificationLevel.l3;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('提醒节奏', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.notifications_none, size: 18),
                  const SizedBox(width: 8),
                  Expanded(child: Text('今日主动打扰剩余 $budgetRemaining 次')),
                ],
              ),
              if (showPrompt) ...[
                const SizedBox(height: 10),
                Text(
                  message ?? item.reason,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: onDismiss,
                    child: const Text('知道了'),
                  ),
                ),
              ] else if (showQueued) ...[
                const SizedBox(height: 8),
                Text(
                  '当前没有剩余预算，这条提醒会在象限变化或切换场景时再投递。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ] else if (showHaptic) ...[
                const SizedBox(height: 8),
                Text(
                  '已记录一次极轻触觉模拟事件，不消耗主动打扰预算。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ] else if (showInteraction) ...[
                const SizedBox(height: 8),
                Text(
                  '本次为用户主动交互，不消耗主动打扰预算。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Coordinates extends StatelessWidget {
  const _Coordinates({required this.state});

  final HomeLiveState state;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('当前坐标', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 14),
        _MetricBar(
          label: '投入度',
          value: state.evaluation.investment,
          color: const Color(0xFF2F6D5A),
        ),
        const SizedBox(height: 14),
        _MetricBar(
          label: '消耗度',
          value: state.evaluation.depletion,
          color: const Color(0xFFB05A36),
        ),
      ],
    );
  }
}

class _MetricBar extends StatelessWidget {
  const _MetricBar({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(label)),
            Text('${(value * 100).round()}%'),
          ],
        ),
        const SizedBox(height: 6),
        LinearProgressIndicator(
          value: value,
          minHeight: 8,
          color: color,
          backgroundColor: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(4),
        ),
      ],
    );
  }
}

class _EvidenceSummary extends StatelessWidget {
  const _EvidenceSummary({required this.state});

  final HomeLiveState state;

  @override
  Widget build(BuildContext context) {
    final window = state.latestWindow;
    final evidence = state.evidence;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('当前证据', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _EvidenceChip(
              label: '心率',
              value: '${window.heartRate.round()} bpm',
            ),
            _EvidenceChip(label: 'HRV', value: '${window.hrv.round()} ms'),
            _EvidenceChip(
              label: '久坐',
              value: '${window.sedentaryMinutes.round()} 分钟',
            ),
            _EvidenceChip(
              label: '输入',
              value: '${(window.inputActivity * 100).round()}%',
            ),
            _EvidenceChip(label: '样本', value: '${evidence.sampleCount} 个窗口'),
          ],
        ),
      ],
    );
  }
}

class _EvidenceChip extends StatelessWidget {
  const _EvidenceChip({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text('$label $value'),
    );
  }
}

class _CalibrationCard extends StatelessWidget {
  // 4.2.6：最近 7 天校准摘要卡片。
  const _CalibrationCard({
    required this.summary,
    required this.latestCorrection,
    required this.busy,
    required this.onUndo,
  });

  final CalibrationSummary? summary;
  final Correction? latestCorrection;
  final bool busy;
  final VoidCallback? onUndo;

  @override
  Widget build(BuildContext context) {
    final value = summary ?? CalibrationSummary.empty();
    // 一致率转成百分点，方便普通用户理解。
    final deltaPoints = (value.consistencyDelta * 100).round();
    final deltaText = deltaPoints > 0 ? '+$deltaPoints%' : '$deltaPoints%';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('最近 7 天校准', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text('纠正次数 ${value.correctionCount}')),
                  Text(
                    // 样本少于 5 条时隐藏变化率，避免给出不稳定结论。
                    value.hasEnoughSamples
                        ? '校准集一致率变化 $deltaText'
                        : '样本不足，暂不展示变化率',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '基于最近 7 天纠正记录估计，当前样本 ${value.sampleCount} 条。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (latestCorrection != null) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '最近一次：${_reasonLabel(latestCorrection!.reason)}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    TextButton(
                      // 4.2.5：最近一条纠正可以直接撤销。
                      onPressed: busy ? null : onUndo,
                      child: const Text('撤销'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _RecommendationCard extends StatelessWidget {
  // 4.2.8～4.2.9：唯一任务推荐及其依据。
  const _RecommendationCard({
    required this.state,
    required this.recommendation,
    required this.recovery,
    required this.onOpenTasks,
  });

  final HomeLiveState state;
  final TaskRecommendation? recommendation;
  final RecoveryRecommendation? recovery;
  final VoidCallback onOpenTasks;

  @override
  Widget build(BuildContext context) {
    final item = recommendation;
    // 苦撑和模糊不发学习任务，只给出当前阶段建议。
    final message = switch (state.evaluation.quadrant) {
      Quadrant.struggle => '当前更适合先恢复，不推送学习任务。',
      Quadrant.fuzzy => '当前判断不够稳定，先保持现有节奏。',
      _ => '暂时没有匹配的启用任务。',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '下一步建议',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            TextButton(onPressed: onOpenTasks, child: const Text('任务库')),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(8),
          ),
          child: item == null
              ? recovery != null &&
                        state.evaluation.quadrant == Quadrant.struggle
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            recovery!.activity.name,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '预计 ${recovery!.activity.expectedMinutes} 分钟 · '
                            '${recovery!.activity.channel}',
                          ),
                          const SizedBox(height: 8),
                          Text(
                            recovery!.reasonText,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      )
                    : Text(message)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      // 任务标题、认知负荷和时长是用户决定是否执行的核心信息。
                      item.task.title,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${item.task.cognitiveLoad.label} · '
                      '预计 ${item.task.estimatedMinutes} 分钟',
                    ),
                    const SizedBox(height: 8),
                    Text(
                      // 推荐依据必须解释“为什么现在推荐它”。
                      item.reasonText,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

Color _quadrantColor(Quadrant quadrant) {
  return switch (quadrant) {
    Quadrant.flow => const Color(0xFF2F6D5A),
    Quadrant.challenge => const Color(0xFFA96B1F),
    Quadrant.idle => const Color(0xFF476B8F),
    Quadrant.struggle => const Color(0xFFA64545),
    Quadrant.fuzzy => const Color(0xFF6B6B6B),
  };
}

Quadrant _quadrantAt(
  double investment,
  double depletion,
  double investmentThreshold,
  double depletionThreshold,
) {
  if ((investment >= fuzzyLower && investment <= fuzzyUpper) ||
      (depletion >= fuzzyLower && depletion <= fuzzyUpper)) {
    return Quadrant.fuzzy;
  }
  final highInvestment = investment >= investmentThreshold;
  final highDepletion = depletion >= depletionThreshold;
  if (highInvestment && !highDepletion) {
    return Quadrant.flow;
  }
  if (highInvestment && highDepletion) {
    return Quadrant.challenge;
  }
  if (!highInvestment && highDepletion) {
    return Quadrant.struggle;
  }
  return Quadrant.fuzzy;
}

String _reasonLabel(CorrectionReason reason) {
  return switch (reason) {
    CorrectionReason.wrongState => '不是这个状态',
    CorrectionReason.wrongScene => '场景标签错了',
    CorrectionReason.inaccurateData => '数据不准',
  };
}

String _quadrantDescription(Quadrant quadrant) {
  return switch (quadrant) {
    Quadrant.flow => '持续输入且切换较少，当前更接近顺流状态。',
    Quadrant.challenge => '投入较高，但心率和久坐证据显示消耗也在上升。',
    Quadrant.idle => '心率高于个人基线、输入很低，并已久坐较长时间。',
    Quadrant.struggle => '投入较低而消耗较高，先恢复比继续加任务更合适。',
    Quadrant.fuzzy => '当前证据还不足以形成稳定判断。',
  };
}
