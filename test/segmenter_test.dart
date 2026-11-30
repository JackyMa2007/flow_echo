import 'package:flow_echo/core/constants.dart';
import 'package:flow_echo/domain/engine/segmenter.dart';
import 'package:flow_echo/domain/models/scene_session.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const segmenter = Segmenter();
  final start = DateTime(2026, 11, 30, 20);

  SceneSession buildSession({
    required int minutes,
    SceneType scene = SceneType.study,
  }) {
    return SceneSession(
      id: 'session-$minutes-${scene.name}',
      scene: scene,
      startedAt: start,
      endedAt: start.add(Duration(minutes: minutes)),
      endReason: 'manual_stop',
    );
  }

  test('19分钟不生成片段', () {
    final segments = segmenter.buildSegments(
      session: buildSession(minutes: 19),
      snapshots: const [],
    );

    expect(segments, isEmpty);
  });

  test('20分钟生成一条片段', () {
    final segments = segmenter.buildSegments(
      session: buildSession(minutes: 20),
      snapshots: const [],
    );

    expect(segments, hasLength(1));
    expect(segments.first.startedAt, start);
    expect(segments.first.endedAt, start.add(const Duration(minutes: 20)));
  });

  test('60分钟生成三条片段', () {
    final segments = segmenter.buildSegments(
      session: buildSession(minutes: 60),
      snapshots: const [],
    );

    expect(segments, hasLength(3));
    expect(segments[0].startedAt, start);
    expect(segments[1].startedAt, start.add(const Duration(minutes: 20)));
    expect(segments[2].startedAt, start.add(const Duration(minutes: 40)));
  });

  test('娱乐片段生成但不会参与训练', () {
    final segments = segmenter.buildSegments(
      session: buildSession(minutes: 60, scene: SceneType.entertainment),
      snapshots: const [],
    );

    expect(segments, hasLength(3));
    expect(segments.every((segment) => !segment.includedInTraining), isTrue);
  });

  test('自习片段参与训练并包含基础特征', () {
    final segments = segmenter.buildSegments(
      session: buildSession(minutes: 20),
      snapshots: const [],
    );
    final segment = segments.single;

    expect(segment.includedInTraining, isTrue);
    expect(segment.features['startHour'], 20);
    expect(segment.features['scene'], 'study');
    expect(segment.features['durationMinutes'], segmentMinutes);
    expect(segment.features['taskType'], 'unknown');
  });

  test('没有结束时间的场景不会生成片段', () {
    final session = SceneSession(
      id: 'running-session',
      scene: SceneType.study,
      startedAt: start,
    );

    final segments = segmenter.buildSegments(
      session: session,
      snapshots: const [],
    );

    expect(segments, isEmpty);
  });
}

///这是 Segmenter 切片工具的单元测试：用几组案例验证，
///时长不足 20 分钟、会话没结束就不生成片段；
///时长够就按每 20 分钟切分，自习片段可用于训练、娱乐片段标记不参与训练，
///同时校验生成的片段时间、基础特征是否正确。
