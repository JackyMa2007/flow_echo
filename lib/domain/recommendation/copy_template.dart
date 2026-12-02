import '../../core/constants.dart';
import '../engine/state_evaluation.dart';
import '../models/recovery_activity.dart';
import 'task_matcher.dart';

/// 一条状态卡文案同时提供标题、正文和短标签。
///
/// 页面只读取这个结果，不再自行拼接“当前处于某状态”等文本，
/// 从而保证断网时所有状态仍有统一、可读的本地文案。
class StateCopy {
  const StateCopy({
    required this.title,
    required this.body,
    required this.shortLabel,
    this.source = CopySource.local,
  });

  final String title;
  final String body;
  final String shortLabel;
  final CopySource source;

  StateCopy copyWith({String? body, CopySource? source}) {
    return StateCopy(
      title: title,
      body: body ?? this.body,
      shortLabel: shortLabel,
      source: source ?? this.source,
    );
  }
}

/// 标记文案来自本地模板还是通过一致性校验的云端润色。
enum CopySource { local, cloud }

/// 4.4.6：本地文案模板。
///
/// 这是所有状态文案的兜底来源。模板会覆盖顺流、攻坚、空转、苦撑、
/// 模糊以及每一种模糊原因；即使完全没有网络，也能生成完整文本。
class CopyTemplate {
  const CopyTemplate();

  StateCopy build({
    required StateEvaluation state,
    required int budgetRemaining,
    TaskRecommendation? task,
    RecoveryRecommendation? recovery,
  }) {
    final continuousMinutes = state.evidence.continuousMinutes.round();
    final sedentaryMinutes = state.evidence.sedentaryMinutes.round();

    final body = switch (state.quadrant) {
      Quadrant.flow => '检测到你正处于顺流，已暂停非必要提醒，今天还剩 $budgetRemaining 次主动打扰。',
      Quadrant.challenge =>
        '你已经持续投入 $continuousMinutes 分钟，先做一个短恢复，不建议现在切换任务。'
            '${task == null ? '' : '当前可优先尝试“${task.task.title}”。'}',
      Quadrant.idle =>
        '最近 $sedentaryMinutes 分钟心率高于个人基线，但输入活跃度很低，'
            '且久坐超过阈值，可能没有真正进入学习。'
            '${task == null ? '' : '可以先做“${task.task.title}”重新启动。'}',
      Quadrant.struggle =>
        '当前投入度较低、消耗度较高，建议先恢复，不推荐继续加任务。'
            '${recovery == null ? '' : '可以尝试“${recovery.activity.name}”。'}',
      Quadrant.fuzzy =>
        '当前数据不足，暂时不给出明确状态。'
            '原因：${state.ambiguityText ?? AmbiguityReason.insufficientData.label}。',
    };

    return StateCopy(
      title: state.quadrant.label,
      body: body,
      shortLabel: switch (state.quadrant) {
        Quadrant.flow => '保持节奏',
        Quadrant.challenge => '短暂恢复',
        Quadrant.idle => '重新启动',
        Quadrant.struggle => '先恢复',
        Quadrant.fuzzy => '继续观察',
      },
    );
  }
}

// 总结：这个文件集中生成四种状态和模糊状态的本地文案；
// 页面只消费结果，断网、云端超时或校验失败时都能直接回退到这里。
