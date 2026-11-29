import '../../core/constants.dart';
import '../engine/state_evaluation.dart';
import '../models/task_item.dart';

/// 4.2.8～4.2.9：首页只接收一个主推荐及其推荐依据。
class TaskRecommendation {
  const TaskRecommendation({
    required this.task,
    required this.score,
    required this.reasonText,
  });

  final TaskItem task;
  // 分数用于内部排序，页面当前不直接展示。
  final double score;
  // 直接面向用户的“为什么推荐它”。
  final String reasonText;
}

/// 4.2.8：根据当前象限过滤、评分并只返回分数最高的一个任务。
class TaskMatcher {
  const TaskMatcher();

  TaskRecommendation? recommend({
    required StateEvaluation state,
    required List<TaskItem> tasks,
    Map<String, double> completionRates = const <String, double>{},
  }) {
    // 苦撑需要恢复，模糊需要继续观察，这两种状态都不强推学习任务。
    if (state.quadrant == Quadrant.struggle ||
        state.quadrant == Quadrant.fuzzy) {
      return null;
    }

    // 先把候选范围缩小到：已启用、适用当前象限、符合负荷偏好。
    final quadrantTasks = tasks
        .where((task) => task.enabled)
        .where((task) => task.suitableQuadrants.contains(state.quadrant))
        .where((task) => _meetsLoadPreference(state.quadrant, task))
        .toList(growable: false);
    if (quadrantTasks.isEmpty) {
      return null;
    }

    // 遍历候选并保存当前最高分；同分时由 _tieBreak 决定顺序。
    TaskItem? best;
    var bestScore = -1.0;
    for (final task in quadrantTasks) {
      final score = _score(state, task, completionRates[task.id] ?? 0.5);
      if (score > bestScore ||
          (score == bestScore && best != null && _tieBreak(task, best) < 0)) {
        best = task;
        bestScore = score;
      }
    }

    if (best == null) {
      return null;
    }
    // 4.2.9：返回任务时同步生成推荐依据，页面不再自行拼接文案。
    return TaskRecommendation(
      task: best,
      score: bestScore,
      reasonText: _reasonFor(state, best),
    );
  }

  bool _meetsLoadPreference(Quadrant quadrant, TaskItem task) {
    // 4.2.8：不同状态对负荷和任务时长的偏好。
    return switch (quadrant) {
      Quadrant.flow => task.cognitiveLoad == CognitiveLoad.high,
      Quadrant.challenge =>
        task.cognitiveLoad == CognitiveLoad.medium &&
            task.estimatedMinutes <= 10,
      Quadrant.idle =>
        task.cognitiveLoad == CognitiveLoad.low && task.estimatedMinutes <= 5,
      Quadrant.struggle || Quadrant.fuzzy => false,
    };
  }

  double _score(StateEvaluation state, TaskItem task, double completionRate) {
    // 象限匹配占主要权重，负荷和时长次之，历史完成率占 10%。
    const quadrantMatch = 1.0;
    final loadMatch = _loadMatchScore(state.quadrant, task.cognitiveLoad);
    final shortTaskBonus = switch (state.quadrant) {
      Quadrant.flow => (1 - task.estimatedMinutes / 60).clamp(0.0, 1.0),
      Quadrant.challenge => (1 - task.estimatedMinutes / 20).clamp(0.0, 1.0),
      Quadrant.idle => (1 - task.estimatedMinutes / 10).clamp(0.0, 1.0),
      Quadrant.struggle || Quadrant.fuzzy => 0.0,
    };
    return quadrantMatch * 0.50 +
        loadMatch * 0.25 +
        shortTaskBonus * 0.15 +
        completionRate.clamp(0.0, 1.0) * 0.10;
  }

  double _loadMatchScore(Quadrant quadrant, CognitiveLoad load) {
    // 每个象限只给出一个期望负荷等级，匹配为 1，不匹配为 0。
    final expected = switch (quadrant) {
      Quadrant.flow => CognitiveLoad.high,
      Quadrant.challenge => CognitiveLoad.medium,
      Quadrant.idle => CognitiveLoad.low,
      Quadrant.struggle || Quadrant.fuzzy => null,
    };
    return load == expected ? 1.0 : 0.0;
  }

  int _tieBreak(TaskItem candidate, TaskItem current) {
    // 同分时优先更短任务；时长也相同时按 ID 保证结果稳定。
    final durationOrder = candidate.estimatedMinutes.compareTo(
      current.estimatedMinutes,
    );
    return durationOrder == 0
        ? candidate.id.compareTo(current.id)
        : durationOrder;
  }

  String _reasonFor(StateEvaluation state, TaskItem task) {
    // 4.2.9：推荐依据必须明确状态、连续时长、负荷和预计完成时间。
    final load = task.cognitiveLoad.label;
    return switch (state.quadrant) {
      Quadrant.flow => '当前处于顺流期，推荐${load}且适配顺流的任务，减少切换。',
      Quadrant.challenge =>
        '当前处于攻坚期，已连续学习${state.evidence.continuousMinutes.round()}分钟，'
            '推荐${task.estimatedMinutes}分钟内可完成的中等负荷任务。',
      Quadrant.idle => '当前处于空转期，推荐低负荷、${task.estimatedMinutes}分钟内可启动的任务，先恢复行动。',
      Quadrant.struggle || Quadrant.fuzzy => '当前状态下不推送学习任务。',
    };
  }
}
