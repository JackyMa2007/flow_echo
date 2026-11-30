import 'package:flow_echo/domain/fingerprint/fingerprint_gate.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const gate = FingerprintGate();

  test('19条样本和14天仍处于观察中', () {
    final result = gate.check(sampleCount: 19, coveredDays: 14);

    expect(result.canInfer, isFalse);
    expect(result.remainingSamples, 1);
    expect(result.reason, '样本数量不足');
  });

  test('20条样本但只有13天仍处于观察中', () {
    final result = gate.check(sampleCount: 20, coveredDays: 13);

    expect(result.canInfer, isFalse);
    expect(result.remainingDays, 1);
    expect(result.reason, '覆盖天数不足');
  });

  test('20条样本且14天可以开始推理', () {
    final result = gate.check(sampleCount: 20, coveredDays: 14);

    expect(result.canInfer, isTrue);
    expect(result.remainingSamples, 0);
    expect(result.remainingDays, 0);
  });

  test('样本和天数都不足时返回具体原因', () {
    final result = gate.check(sampleCount: 8, coveredDays: 5);

    expect(result.canInfer, isFalse);
    expect(result.reason, '样本数量和覆盖天数均不足');
  });
}

// 总结：这些测试锁定了指纹门槛的关键边界——19条不行、13天不行、20条且14天才行。
