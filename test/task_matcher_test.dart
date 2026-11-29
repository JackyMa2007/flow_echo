import 'package:flow_echo/core/constants.dart';
import 'package:flow_echo/domain/engine/evidence.dart';
import 'package:flow_echo/domain/engine/state_evaluation.dart';
import 'package:flow_echo/domain/models/task_item.dart';
import 'package:flow_echo/domain/recommendation/task_matcher.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const matcher = TaskMatcher();
  final tasks = [
    const TaskItem(
      id: 'high-long',
      title: '综合推导',
      cognitiveLoad: CognitiveLoad.high,
      suitableQuadrants: {Quadrant.flow},
      estimatedMinutes: 20,
    ),
    const TaskItem(
      id: 'high-short',
      title: '知识框架',
      cognitiveLoad: CognitiveLoad.high,
      suitableQuadrants: {Quadrant.flow},
      estimatedMinutes: 15,
    ),
    const TaskItem(
      id: 'medium',
      title: '订正错题',
      cognitiveLoad: CognitiveLoad.medium,
      suitableQuadrants: {Quadrant.challenge},
      estimatedMinutes: 10,
    ),
    const TaskItem(
      id: 'low',
      title: '整理桌面',
      cognitiveLoad: CognitiveLoad.low,
      suitableQuadrants: {Quadrant.idle},
      estimatedMinutes: 5,
    ),
  ];

  StateEvaluation state(Quadrant quadrant) {
    return StateEvaluation(
      quadrant: quadrant,
      investment: 0.7,
      depletion: 0.7,
      confidence: 0.8,
      investmentThreshold: investmentHighThreshold,
      depletionThreshold: depletionHighThreshold,
      evidence: Evidence(
        heartRate: 80,
        baselineHeartRate: 72,
        heartRateZ: 1,
        hrv: 50,
        baselineHrv: 55,
        hrvDrop: 0.1,
        sedentaryMinutes: 45,
        sedentaryScore: 0.5,
        inputActivity: 0.7,
        inputScore: 1,
        unlockScore: 0,
        switchPenalty: 0,
        continuityScore: 0.8,
        continuousMinutes: 32,
        sceneRelevance: 1,
        investment: 0.7,
        depletion: 0.7,
        confidence: 0.8,
        sampleCount: 12,
        hasCompleteData: true,
        hasLargeGap: false,
        idleTripleSatisfied: false,
      ),
    );
  }

  test('顺流只返回一个最高负荷任务并包含推荐依据', () {
    final result = matcher.recommend(state: state(Quadrant.flow), tasks: tasks);

    expect(result, isNotNull);
    expect(result!.task.cognitiveLoad, CognitiveLoad.high);
    expect(result.task.id, 'high-short');
    expect(result.reasonText, contains('顺流'));
  });

  test('攻坚优先返回十分钟内的中等任务', () {
    final result = matcher.recommend(
      state: state(Quadrant.challenge),
      tasks: tasks,
    );

    expect(result!.task.id, 'medium');
    expect(result.reasonText, contains('10分钟内'));
  });

  test('空转返回低负荷五分钟任务，苦撑和模糊不推送学习任务', () {
    expect(
      matcher.recommend(state: state(Quadrant.idle), tasks: tasks)!.task.id,
      'low',
    );
    expect(
      matcher.recommend(state: state(Quadrant.struggle), tasks: tasks),
      isNull,
    );
    expect(
      matcher.recommend(state: state(Quadrant.fuzzy), tasks: tasks),
      isNull,
    );
  });
}
