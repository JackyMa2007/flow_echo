import 'dart:convert';

import 'package:flow_echo/core/constants.dart';
import 'package:flow_echo/domain/engine/evidence.dart';
import 'package:flow_echo/domain/engine/state_evaluation.dart';
import 'package:flow_echo/domain/recommendation/cloud_polisher.dart';
import 'package:flow_echo/domain/recommendation/copy_template.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const template = CopyTemplate();
  const validator = SemanticConsistencyValidator();

  test('本地模板覆盖所有状态和模糊原因', () {
    for (final quadrant in Quadrant.values) {
      final copy = template.build(
        state: _evaluation(quadrant),
        budgetRemaining: 2,
      );
      expect(copy.title, quadrant.label);
      expect(copy.body, isNotEmpty);
    }

    final fuzzy = template.build(
      state: _evaluation(
        Quadrant.fuzzy,
        ambiguityReason: AmbiguityReason.featureConflict,
      ),
      budgetRemaining: 2,
    );
    expect(fuzzy.body, contains('生理与输入特征冲突'));
  });

  test('语义校验拒绝错误状态码、改动数字和改写象限', () {
    expect(
      validator.validate(
        expectedStateCode: 'idle',
        returnedStateCode: 'flow',
        templateText: '最近 45 分钟可能没有真正进入学习。',
        polishedText: '最近 45 分钟可能没有真正进入学习。',
      ),
      isNotNull,
    );
    expect(
      validator.validate(
        expectedStateCode: 'idle',
        returnedStateCode: 'idle',
        templateText: '最近 45 分钟可能没有真正进入学习。',
        polishedText: '最近 30 分钟可能没有真正进入学习。',
      ),
      isNotNull,
    );
    expect(
      validator.validate(
        expectedStateCode: 'idle',
        returnedStateCode: 'idle',
        templateText: '最近 45 分钟可能没有真正进入学习。',
        polishedText: '你现在处于顺流，最近 45 分钟表现很好。',
      ),
      isNotNull,
    );
  });

  test('云端润色通过校验后返回文本，失败时返回 null', () async {
    final valid = CloudPolisher(
      endpoint: 'https://example.test/v1/polish',
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'stateCode': 'idle',
            'polishedText': '最近 45 分钟你的心率比平时高，可能没有真正学进去。',
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      ),
    );
    expect(
      await valid.polish(
        stateCode: 'idle',
        investment: 0.3,
        depletion: 0.4,
        confidence: 0.8,
        templateText: '最近 45 分钟可能没有真正进入学习。',
      ),
      contains('最近 45 分钟'),
    );

    final invalid = CloudPolisher(
      endpoint: 'https://example.test/v1/polish',
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({'stateCode': 'flow', 'polishedText': '最近 45 分钟你的表现很好。'}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      ),
    );
    expect(
      await invalid.polish(
        stateCode: 'idle',
        investment: 0.3,
        depletion: 0.4,
        confidence: 0.8,
        templateText: '最近 45 分钟可能没有真正进入学习。',
      ),
      isNull,
    );
  });
}

StateEvaluation _evaluation(
  Quadrant quadrant, {
  AmbiguityReason? ambiguityReason,
}) {
  return StateEvaluation(
    quadrant: quadrant,
    investment: 0.65,
    depletion: 0.35,
    confidence: 0.8,
    investmentThreshold: 0.55,
    depletionThreshold: 0.55,
    ambiguityReason: ambiguityReason,
    evidence: Evidence(
      heartRate: 80,
      baselineHeartRate: 72,
      heartRateZ: 1.4,
      hrv: 45,
      baselineHrv: 52,
      hrvDrop: 0.13,
      sedentaryMinutes: 45,
      sedentaryScore: 0.7,
      inputActivity: 0.2,
      inputScore: 0.2,
      unlockScore: 0.2,
      switchPenalty: 0.1,
      continuityScore: 0.8,
      continuousMinutes: 45,
      sceneRelevance: 1,
      investment: 0.65,
      depletion: 0.35,
      confidence: 0.8,
      sampleCount: 12,
      hasCompleteData: true,
      hasLargeGap: false,
      idleTripleSatisfied: quadrant == Quadrant.idle,
    ),
  );
}

// 总结：这组测试验证本地模板全覆盖、语义一致性拒绝规则和云端失败返回 null。
